package core

import (
	"context"
	"errors"
	"io"
	"os"
	"sync"
	"sync/atomic"
)

type DocumentOptions struct {
	Cache      CacheOptions
	OnProgress func(IndexProgress)
}

type DocumentInfo struct {
	File      File
	Records   int64
	CacheHit  bool
	BytesRead int64
	Closed    bool
}

type Document struct {
	mu        sync.RWMutex
	file      File
	reader    ReadFile
	index     *Index
	temporary string
	cacheHit  bool
	bytes     atomic.Int64
	closed    bool
}

func OpenDocument(ctx context.Context, source Source, name string, options DocumentOptions) (document *Document, err error) {
	if err := prepareCache(options.Cache); err != nil {
		return nil, err
	}
	file, err := source.Stat(ctx, name)
	if err != nil {
		return nil, err
	}
	r, err := source.Open(ctx, file.Path)
	if err != nil {
		return nil, err
	}
	success := false
	defer func() {
		if !success {
			err = errors.Join(err, r.Close())
		}
	}()
	doc := &Document{file: file, reader: r}
	reader := &countedReaderAt{ctx: ctx, reader: r, bytes: &doc.bytes}
	var index *Index
	if options.Cache.Directory == "" {
		index, doc.temporary, err = temporaryIndex(ctx, reader, file, options.OnProgress)
	} else {
		index, doc.cacheHit, err = openCachedIndex(ctx, reader, file, options.Cache, options.OnProgress)
	}
	if err != nil {
		return nil, err
	}
	defer func() {
		if !success {
			err = errors.Join(err, index.Close())
			if doc.temporary != "" {
				err = errors.Join(err, os.Remove(doc.temporary))
			}
		}
	}()
	fresh, err := source.Stat(ctx, file.Path)
	if err != nil {
		return nil, err
	}
	if file != fresh {
		return nil, ErrSourceChanged
	}
	doc.index = index
	success = true
	return doc, nil
}

func temporaryIndex(ctx context.Context, reader io.ReaderAt, file File, progress func(IndexProgress)) (index *Index, filename string, err error) {
	temp, err := os.CreateTemp("", "logfinder-document-*.idx")
	if err != nil {
		return nil, "", err
	}
	filename = temp.Name()
	if err := temp.Close(); err != nil {
		return nil, "", errors.Join(err, os.Remove(filename))
	}
	success := false
	defer func() {
		if !success {
			err = errors.Join(err, os.Remove(filename))
		}
	}()
	if err := BuildIndex(ctx, reader, file, filename, progress); err != nil {
		return nil, filename, err
	}
	index, err = OpenIndex(filename, file)
	if err != nil {
		return nil, filename, err
	}
	success = true
	return index, filename, nil
}

func (d *Document) Info() DocumentInfo {
	d.mu.RLock()
	defer d.mu.RUnlock()
	return DocumentInfo{File: d.file, Records: d.index.Count(), CacheHit: d.cacheHit, BytesRead: d.bytes.Load(), Closed: d.closed}
}

func (d *Document) Page(ctx context.Context, offset int64, limit int) (Page, error) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	if d.closed {
		return Page{}, ErrClosed
	}
	return d.index.Page(ctx, &countedReaderAt{ctx: ctx, reader: d.reader, bytes: &d.bytes}, offset, limit)
}

func (d *Document) Search(ctx context.Context, query Query, offset int64, limit, budget int) (SearchPage, error) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	if d.closed {
		return SearchPage{}, ErrClosed
	}
	return d.index.Search(ctx, &countedReaderAt{ctx: ctx, reader: d.reader, bytes: &d.bytes}, query, offset, limit, budget)
}

func (d *Document) Tail(ctx context.Context, limit int) ([]Entry, error) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	if d.closed {
		return nil, ErrClosed
	}
	if limit <= 0 || limit > MaxPageRecords {
		return nil, errors.New("invalid tail limit")
	}
	lines, err := d.index.tailLines(ctx, &countedReaderAt{ctx: ctx, reader: d.reader, bytes: &d.bytes}, limit)
	if err != nil {
		return nil, err
	}
	entries := make([]Entry, 0, len(lines))
	for _, line := range lines {
		if err := ctx.Err(); err != nil {
			return entries, err
		}
		entries = append(entries, ParseLine(d.file.Path, line))
	}
	return entries, nil
}

func (d *Document) Close() error {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.closed {
		return nil
	}
	d.closed = true
	err := errors.Join(d.index.Close(), d.reader.Close())
	if d.temporary != "" {
		err = errors.Join(err, os.Remove(d.temporary))
	}
	return err
}
