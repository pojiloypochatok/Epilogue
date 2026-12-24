package main

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"log-explorer/core"
	"log-explorer/source/sftp"
)

const displayPageSize = 250

type scanLimits struct {
	MaxFiles       int
	LinesPerFile   int
	MaxFileBytes   int64
	MaxResultBytes int64
	IOWorkers      int
	ParseWorkers   int
}

type session struct {
	cache    string
	target   target
	source   core.Source
	remote   *sftp.Source
	options  core.CacheOptions
	document *core.Document
	entries  []core.Entry
	sorted   []core.Entry
	byTime   bool
	query    core.Query
	filtered []int
}

type page struct {
	Entries []core.Entry
	Records []int64 `json:",omitempty"`
	Next    int64
	Offset  int64
	Total   int64
	Done    bool
}

type scanResult struct {
	Files   []string
	Count   int
	Warning string
}

type result struct {
	Page     *page              `json:"page,omitempty"`
	Document *core.DocumentInfo `json:"document,omitempty"`
	Scan     *scanResult        `json:"scan,omitempty"`
}

type searchProgress struct {
	Current int64
	Total   int64
}

type connectionProgress struct {
	Stage string
}

type progress struct {
	Connection *connectionProgress `json:"connection,omitempty"`
	Scan       *core.ScanProgress  `json:"scan,omitempty"`
	Index      *core.IndexProgress `json:"index,omitempty"`
	Search     *searchProgress     `json:"search,omitempty"`
}

func (s *session) reset() error {
	var err error
	if s.document != nil {
		err = s.document.Close()
		s.document = nil
	}
	if s.remote != nil {
		err = errors.Join(err, s.remote.Close())
	}
	s.source, s.remote = nil, nil
	return err
}

func (s *session) connect(ctx context.Context, t target) error {
	source, remote, ns, err := t.connect(ctx)
	if err != nil {
		return err
	}
	if err := s.reset(); err != nil {
		if remote != nil {
			err = errors.Join(err, remote.Close())
		}
		return err
	}
	s.source, s.remote, s.target = source, remote, t
	s.options = core.CacheOptions{Directory: s.cache, Namespace: ns}
	return nil
}

func (s *session) run(ctx context.Context, req request, report func(progress)) (response result, err error) {
	switch req.Method {
	case "snapshot":
		p, err := s.snapshot(ctx, req)
		return result{Page: &p}, err
	case "disconnect":
		err := s.reset()
		s.entries, s.sorted, s.filtered = nil, nil, nil
		s.query, s.byTime = core.Query{}, false
		return result{}, err
	case "close":
		if s.document == nil {
			return result{}, nil
		}
		err := s.document.Close()
		s.document = nil
		return result{}, err
	case "scan", "open":
		report(progress{Connection: &connectionProgress{Stage: "connecting"}})
		if s.source == nil || req.Target != s.target {
			if err := s.connect(ctx, req.Target); err != nil {
				return result{}, err
			}
		}
	case "page", "tail", "search":
		if s.document == nil {
			return result{}, errors.New("no open file; reopen the file to continue")
		}
	default:
		return result{}, errors.New("unknown operation")
	}

	if s.remote != nil {
		remote := s.remote
		done := make(chan struct{})
		stop := context.AfterFunc(ctx, func() {
			remote.Close()
			close(done)
		})
		defer func() {
			if !stop() {
				<-done
				_ = s.reset()
				if err != nil {
					err = ctx.Err()
				}
			}
		}()
	}

	switch req.Method {
	case "scan":
		report(progress{Connection: &connectionProgress{Stage: "reading"}})
		source := &discoveredSource{Source: s.source}
		limits := req.Scan
		options := core.DefaultScanOptions()
		if limits.LinesPerFile != 0 {
			options.LinesPerFile = limits.LinesPerFile
		}
		if limits.MaxFileBytes != 0 {
			options.MaxFileBytes = limits.MaxFileBytes
		}
		options.MaxFiles, options.MaxResultBytes = limits.MaxFiles, limits.MaxResultBytes
		options.IOWorkers, options.ParseWorkers = limits.IOWorkers, limits.ParseWorkers
		options.Cache = s.options
		options.OnProgress = func(p core.ScanProgress) { report(progress{Scan: &p}) }
		entries, err := core.Scan(ctx, source, req.Path, options)
		if err != nil && (ctx.Err() != nil || len(source.files) == 0) {
			return result{}, err
		}
		report(progress{Connection: &connectionProgress{Stage: "preparing"}})
		s.entries, s.filtered, s.byTime = entries, nil, false
		s.sorted = nil
		slices.Sort(source.files)
		snapshot := scanResult{Files: source.files, Count: len(entries)}
		if err != nil {
			snapshot.Warning = err.Error()
		}
		return result{Scan: &snapshot}, nil
	case "open":
		report(progress{Connection: &connectionProgress{Stage: "reading"}})
		document, err := core.OpenDocument(ctx, s.source, req.Path, core.DocumentOptions{
			Cache:      s.options,
			OnProgress: func(p core.IndexProgress) { report(progress{Index: &p}) },
		})
		if err != nil {
			return result{}, err
		}
		if s.document != nil {
			if err := s.document.Close(); err != nil {
				s.document = nil
				return result{}, errors.Join(err, document.Close())
			}
		}
		report(progress{Connection: &connectionProgress{Stage: "preparing"}})
		s.document = document
		info := document.Info()
		return result{Document: &info}, nil
	case "page":
		p, err := s.document.Page(ctx, req.Offset, pageLimit(req))
		return result{Page: &page{
			Entries: p.Entries, Offset: req.Offset, Next: p.Next, Total: p.Total, Done: p.Next >= p.Total,
		}}, err
	case "tail":
		entries, err := s.document.Tail(ctx, displayPageSize)
		total := s.document.Info().Records
		return result{Page: &page{
			Entries: entries, Offset: total - int64(len(entries)), Next: total, Total: total, Done: true,
		}}, err
	case "search":
		p, err := s.search(ctx, req, report)
		return result{Page: &p}, err
	}
	return result{}, fmt.Errorf("unhandled operation %q", req.Method)
}

func pageLimit(req request) int {
	if req.Limit <= 0 {
		return displayPageSize
	}
	return min(req.Limit, core.MaxPageRecords)
}

func (s *session) snapshot(ctx context.Context, req request) (page, error) {
	entries := s.entries
	if req.ByTime != s.byTime {
		if req.ByTime {
			entries = slices.Clone(entries)
			core.SortByTime(entries)
		}
		s.filtered = nil
	}
	// Keep the original scan order so sorting is reversible.
	if req.ByTime {
		if s.byTime {
			entries = s.sorted
		} else {
			s.sorted = entries
		}
	} else {
		s.sorted = nil
	}
	s.byTime = req.ByTime
	if s.filtered == nil || req.Query != s.query {
		indices, err := core.Filter(ctx, entries, req.Query)
		if err != nil {
			return page{}, err
		}
		s.filtered, s.query = indices, req.Query
	}
	total := int64(len(s.filtered))
	if req.Offset < 0 || req.Offset > total {
		return page{}, errors.New("invalid snapshot offset")
	}
	p := page{Offset: req.Offset, Next: req.Offset, Total: total}
	var size int
	for position := req.Offset; position < min(req.Offset+int64(pageLimit(req)), total); position++ {
		ordered := position
		if req.Descending && req.ByTime {
			ordered = total - 1 - position
		}
		index := s.filtered[ordered]
		entry := entries[index]
		size += len(entry.Raw) + len(entry.Message) + len(entry.File)
		if size > core.MaxPageBytes && len(p.Entries) > 0 {
			break
		}
		p.Entries = append(p.Entries, entry)
		p.Next++
	}
	p.Done = p.Next == total
	return p, nil
}

func (s *session) search(ctx context.Context, req request, report func(progress)) (page, error) {
	total := s.document.Info().Records
	p := page{Offset: req.Offset, Next: req.Offset, Total: total}
	lastUpdate := time.Now()
	for {
		chunk, err := s.document.Search(ctx, req.Query, p.Next, pageLimit(req), core.MaxPageRecords)
		if err != nil {
			return page{}, err
		}
		p.Next, p.Done = chunk.Next, chunk.Done
		for _, match := range chunk.Matches {
			p.Entries = append(p.Entries, match.Entry)
			p.Records = append(p.Records, match.Record)
		}
		if p.Done || len(p.Entries) > 0 {
			return p, nil
		}
		if time.Since(lastUpdate) >= 100*time.Millisecond {
			report(progress{Search: &searchProgress{Current: p.Next, Total: total}})
			lastUpdate = time.Now()
		}
	}
}
