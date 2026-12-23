package core

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"slices"
	"strings"
	"sync/atomic"
)

type lineRing struct {
	values []string
	head   int
	count  int
	bytes  int
	limit  int
}

func (r *lineRing) add(value string) {
	if r.values == nil {
		r.values = make([]string, r.limit)
	}
	for r.count > 0 && (r.count == r.limit || r.bytes+len(value) > MaxTailBytes) {
		r.bytes -= len(r.values[r.head])
		r.values[r.head] = ""
		r.head = (r.head + 1) % r.limit
		r.count--
	}
	r.values[(r.head+r.count)%r.limit] = value
	r.count++
	r.bytes += len(value)
}

func (r *lineRing) lines() []string {
	lines := make([]string, r.count)
	for i := range lines {
		lines[i] = r.values[(r.head+i)%r.limit]
	}
	return lines
}

func ReadTail(reader io.Reader, limit int) ([]string, error) {
	if limit <= 0 || limit > MaxPageRecords {
		return nil, errors.New("line limit must be positive")
	}
	scanner := bufio.NewScanner(reader)
	scanner.Buffer(make([]byte, 4096), maxLineBytes+1)
	ring := lineRing{limit: limit}
	for scanner.Scan() {
		ring.add(scanner.Text())
	}
	return ring.lines(), scanner.Err()
}

func readTailAt(ctx context.Context, reader io.ReaderAt, size int64, limit int, buffer []byte) ([]string, error) {
	lines := make([]string, 0, limit)
	var fragments []string
	pending, used := 0, 0
	finish := func(first []byte) error {
		length := len(first) + pending
		if length > maxLineBytes {
			return fmt.Errorf("log line exceeds %d bytes", maxLineBytes)
		}
		if len(fragments) == 0 {
			lines = append(lines, string(bytes.TrimSuffix(first, []byte{'\r'})))
		} else {
			var joined strings.Builder
			joined.Grow(length)
			joined.Write(first)
			for i := len(fragments) - 1; i >= 0; i-- {
				joined.WriteString(fragments[i])
			}
			lines = append(lines, strings.TrimSuffix(joined.String(), "\r"))
			clear(fragments)
			fragments = fragments[:0]
		}
		used += length
		pending = 0
		return nil
	}
	for end := size; end > 0; {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		start := max(int64(0), end-int64(len(buffer)))
		block := buffer[:int(end-start)]
		n, err := reader.ReadAt(block, start)
		if err != nil && err != io.EOF {
			return nil, err
		}
		if n != len(block) {
			return nil, io.ErrUnexpectedEOF
		}
		pos := len(block)
		if end == size && pos > 0 && block[pos-1] == '\n' {
			pos--
		}
		for pos > 0 {
			newline := bytes.LastIndexByte(block[:pos], '\n')
			fragment := block[newline+1 : pos]
			if len(fragment)+pending > maxLineBytes {
				return nil, fmt.Errorf("log line exceeds %d bytes", maxLineBytes)
			}
			if used+pending+len(fragment) > MaxTailBytes {
				slices.Reverse(lines)
				return lines, nil
			}
			if newline < 0 {
				if len(fragment) > 0 {
					fragments = append(fragments, string(fragment))
					pending += len(fragment)
				}
				break
			}
			if err := finish(fragment); err != nil {
				return nil, err
			}
			if len(lines) == limit {
				slices.Reverse(lines)
				return lines, nil
			}
			pos = newline
		}
		end = start
	}
	if size > 0 {
		if err := finish(nil); err != nil {
			return nil, err
		}
	}
	slices.Reverse(lines)
	return lines, nil
}

type countedReaderAt struct {
	ctx    context.Context
	reader io.ReaderAt
	bytes  *atomic.Int64
}

func (r *countedReaderAt) ReadAt(p []byte, offset int64) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	n, err := r.reader.ReadAt(p, offset)
	r.bytes.Add(int64(n))
	return n, err
}

type scanReader struct {
	ctx      context.Context
	reader   io.Reader
	progress func(int64)
}

func (r *scanReader) Read(p []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	n, err := r.reader.Read(p)
	if n > 0 && r.progress != nil {
		r.progress(int64(n))
	}
	return n, err
}
