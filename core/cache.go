package core

import (
	"context"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
)

func prepareCache(cache CacheOptions) error {
	if cache.Directory == "" {
		return nil
	}
	if cache.Namespace == "" {
		return errors.New("index cache requires a source namespace")
	}
	if err := os.MkdirAll(cache.Directory, 0700); err != nil {
		return fmt.Errorf("index cache: %w", err)
	}
	return nil
}

func cachedJSONTail(ctx context.Context, reader io.ReaderAt, file File, options ScanOptions) ([]string, bool, error) {
	index, hit, err := openCachedIndex(ctx, reader, file, options.Cache, nil)
	if err != nil {
		return nil, false, err
	}
	lines, readErr := index.tailLines(ctx, reader, options.LinesPerFile)
	return lines, hit, errors.Join(readErr, index.Close())
}

func openCachedIndex(ctx context.Context, reader io.ReaderAt, file File, cache CacheOptions, progress func(IndexProgress)) (*Index, bool, error) {
	key := sha256.Sum256([]byte(cache.Namespace + "\x00" + file.Path))
	filename := filepath.Join(cache.Directory, fmt.Sprintf("%x.idx", key))
	index, err := OpenIndex(filename, file)
	hit := err == nil
	if errors.Is(err, os.ErrNotExist) || errors.Is(err, ErrIndexStale) {
		if err := BuildIndex(ctx, reader, file, filename, progress); err != nil {
			return nil, false, err
		}
		index, err = OpenIndex(filename, file)
	}
	if err != nil {
		return nil, false, fmt.Errorf("open cached index %s: %w", filename, err)
	}
	return index, hit, nil
}

func (i *Index) tailLines(ctx context.Context, reader io.ReaderAt, limit int) ([]string, error) {
	count := int(min(int64(limit), i.count))
	if count == 0 {
		return nil, nil
	}
	firstRecord := i.count - int64(count)
	refs := make([]byte, count*indexRecordBytes)
	if _, err := i.file.ReadAt(refs, indexHeaderBytes+firstRecord*indexRecordBytes); err != nil {
		return nil, err
	}
	var end int64
	selected := 0
	for n := count - 1; n >= 0; n-- {
		ref := refs[n*indexRecordBytes : (n+1)*indexRecordBytes]
		start, length := int64(binary.LittleEndian.Uint64(ref[:8])), int64(binary.LittleEndian.Uint64(ref[8:]))
		if start < 0 || length < 0 || length > MaxRecordBytes || start > i.size || length > i.size-start {
			return nil, errors.New("invalid tail offset in index")
		}
		if selected == 0 {
			end = start + length
		}
		if end-start > MaxTailBytes {
			break
		}
		selected++
	}
	page, err := i.readPage(ctx, reader, i.count-int64(selected), selected)
	return page, err
}
