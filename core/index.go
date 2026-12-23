package core

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
)

type IndexProgress struct {
	Bytes      int64
	TotalBytes int64
	Records    int64
}

type Index struct {
	file  *os.File
	count int64
	size  int64
	name  string
}

type Page struct {
	Entries []Entry
	Next    int64
	Total   int64
}

func BuildIndex(ctx context.Context, reader io.ReaderAt, source File, destination string, progress func(IndexProgress)) (err error) {
	if source.Size < 0 || source.Path == "" || (source.Format != FormatLines && source.Format != FormatJSON) {
		return errors.New("invalid index source")
	}
	temp, err := os.CreateTemp(filepath.Dir(destination), ".log-index-*")
	if err != nil {
		return fmt.Errorf("create index: %w", err)
	}
	published := false
	closed := false
	defer func() {
		if !published {
			if !closed {
				err = errors.Join(err, temp.Close())
			}
			err = errors.Join(err, os.Remove(temp.Name()))
		}
	}()
	if _, err = temp.Write(make([]byte, indexHeaderBytes)); err != nil {
		return err
	}
	writer := bufio.NewWriterSize(temp, tailBlockBytes)
	var count int64
	emit := func(start, end int64) error {
		if err := ctx.Err(); err != nil {
			return err
		}
		if end-start > MaxRecordBytes {
			return fmt.Errorf("record at byte %d exceeds %d bytes", start, MaxRecordBytes)
		}
		var record [indexRecordBytes]byte
		binary.LittleEndian.PutUint64(record[:8], uint64(start))
		binary.LittleEndian.PutUint64(record[8:], uint64(end-start))
		if _, err := writer.Write(record[:]); err != nil {
			return err
		}
		count++
		return nil
	}
	var supplied int64
	input := &scanReader{ctx: ctx, reader: io.NewSectionReader(reader, 0, source.Size), progress: func(n int64) {
		supplied += n
		if progress != nil {
			progress(IndexProgress{Bytes: supplied, TotalBytes: source.Size, Records: count})
		}
	}}
	if source.Format == FormatJSON {
		err = walkJSON(input, func(start, end int64, _ []byte) error { return emit(start, end) })
	} else {
		err = indexLines(input, emit)
	}
	if err != nil {
		return &FileError{Path: source.Path, Operation: "index", Err: err}
	}
	if err = ctx.Err(); err != nil {
		return err
	}
	if err = writer.Flush(); err != nil {
		return err
	}
	header := makeIndexHeader(source, count)
	if _, err = temp.WriteAt(header[:], 0); err != nil {
		return err
	}
	if err = temp.Sync(); err != nil {
		return err
	}
	closed = true
	if err = temp.Close(); err != nil {
		return err
	}
	if err = os.Rename(temp.Name(), destination); err != nil {
		return fmt.Errorf("publish index: %w", err)
	}
	published = true
	if progress != nil {
		progress(IndexProgress{Bytes: source.Size, TotalBytes: source.Size, Records: count})
	}
	return nil
}

func makeIndexHeader(source File, count int64) [indexHeaderBytes]byte {
	var header [indexHeaderBytes]byte
	copy(header[:8], indexMagic)
	binary.LittleEndian.PutUint64(header[8:16], uint64(source.Size))
	binary.LittleEndian.PutUint64(header[16:24], uint64(source.ModifiedNS))
	binary.LittleEndian.PutUint64(header[24:32], uint64(count))
	identity := sha256.Sum256(append([]byte(source.Path+"\x00"), byte(source.Format)))
	copy(header[32:], identity[:])
	return header
}

func OpenIndex(filename string, source File) (*Index, error) {
	if source.Size < 0 || source.Path == "" || (source.Format != FormatLines && source.Format != FormatJSON) {
		return nil, errors.New("invalid index source")
	}
	f, err := os.Open(filename)
	if err != nil {
		return nil, err
	}
	index, readErr := loadIndex(f, source)
	if readErr != nil {
		return nil, errors.Join(readErr, f.Close())
	}
	return index, nil
}

func loadIndex(f *os.File, source File) (*Index, error) {
	var header [indexHeaderBytes]byte
	if _, err := io.ReadFull(f, header[:]); err != nil {
		return nil, err
	}
	count := int64(binary.LittleEndian.Uint64(header[24:32]))
	wanted := makeIndexHeader(source, count)
	if header != wanted {
		return nil, ErrIndexStale
	}
	info, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if count < 0 || (info.Size()-indexHeaderBytes)/indexRecordBytes != count || info.Size() < indexHeaderBytes || (info.Size()-indexHeaderBytes)%indexRecordBytes != 0 {
		return nil, errors.New("invalid index length")
	}
	return &Index{file: f, count: count, size: source.Size, name: source.Path}, nil
}

func (i *Index) Count() int64 { return i.count }
func (i *Index) Close() error { return i.file.Close() }

func (i *Index) Page(ctx context.Context, source io.ReaderAt, offset int64, limit int) (Page, error) {
	raw, err := i.readPage(ctx, source, offset, limit)
	page := Page{Next: offset, Total: i.count}
	if err != nil {
		return page, err
	}
	page.Entries = make([]Entry, 0, len(raw))
	for _, line := range raw {
		if err := ctx.Err(); err != nil {
			return page, err
		}
		page.Entries = append(page.Entries, ParseLine(i.name, line))
		page.Next++
	}
	return page, nil
}

func (i *Index) readPage(ctx context.Context, source io.ReaderAt, offset int64, limit int) ([]string, error) {
	var lines []string
	if offset < 0 || offset > i.count || limit <= 0 || limit > MaxPageRecords {
		return lines, errors.New("invalid page range")
	}
	count := int(min(int64(limit), i.count-offset))
	refs := make([]byte, count*indexRecordBytes)
	if _, err := i.file.ReadAt(refs, indexHeaderBytes+offset*indexRecordBytes); err != nil && len(refs) > 0 {
		return lines, err
	}
	var first, end int64
	selected := 0
	for n := 0; n < count; n++ {
		if err := ctx.Err(); err != nil {
			return lines, err
		}
		ref := refs[n*indexRecordBytes : (n+1)*indexRecordBytes]
		start, length := int64(binary.LittleEndian.Uint64(ref[:8])), int64(binary.LittleEndian.Uint64(ref[8:]))
		if start < 0 || length < 0 || length > MaxRecordBytes || start > i.size || length > i.size-start {
			return lines, errors.New("invalid record offset in index")
		}
		if n == 0 {
			first = start
		}
		if n > 0 && start < end {
			return lines, errors.New("non-monotonic index offsets")
		}
		if start+length-first > MaxPageBytes {
			break
		}
		end = start + length
		selected++
	}
	if selected == 0 {
		return lines, nil
	}
	data := make([]byte, int(end-first))
	if _, err := source.ReadAt(data, first); err != nil && len(data) > 0 {
		return lines, fmt.Errorf("read %s at %d: %w", i.name, first, err)
	}
	for n := 0; n < selected; n++ {
		if err := ctx.Err(); err != nil {
			return lines, err
		}
		ref := refs[n*indexRecordBytes : (n+1)*indexRecordBytes]
		start, length := int64(binary.LittleEndian.Uint64(ref[:8]))-first, int64(binary.LittleEndian.Uint64(ref[8:]))
		lines = append(lines, string(bytes.TrimRight(data[start:start+length], "\r\n")))
	}
	return lines, nil
}

type Match struct {
	Record int64
	Entry  Entry
}
type SearchPage struct {
	Matches []Match
	Next    int64
	Done    bool
}

func (i *Index) Search(ctx context.Context, source io.ReaderAt, query Query, offset int64, limit, budget int) (SearchPage, error) {
	result := SearchPage{Next: offset}
	if offset < 0 || offset > i.count || limit <= 0 || limit > MaxPageRecords || budget <= 0 || budget > MaxPageRecords {
		return result, errors.New("invalid search range")
	}
	m := newMatcher(query)
	page, err := i.Page(ctx, source, result.Next, budget)
	if err != nil {
		return result, err
	}
	for _, entry := range page.Entries {
		record := result.Next
		result.Next++
		if !m.match(entry) {
			continue
		}
		result.Matches = append(result.Matches, Match{Record: record, Entry: entry})
		if len(result.Matches) == limit {
			result.Done = result.Next == i.count
			return result, nil
		}
	}
	result.Done = result.Next == i.count
	return result, nil
}

func indexLines(reader io.Reader, emit func(int64, int64) error) error {
	buffer := bufio.NewReaderSize(reader, tailBlockBytes)
	var start, end int64
	for {
		chunk, err := buffer.ReadSlice('\n')
		end += int64(len(chunk))
		if end-start > MaxRecordBytes {
			return fmt.Errorf("line at byte %d exceeds %d bytes", start, MaxRecordBytes)
		}
		if err == bufio.ErrBufferFull {
			continue
		}
		if err != nil && err != io.EOF {
			return err
		}
		if end > start {
			if err := emit(start, end); err != nil {
				return err
			}
			start = end
		}
		if err == io.EOF {
			return nil
		}
	}
}
