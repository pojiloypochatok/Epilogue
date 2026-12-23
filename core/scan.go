package core

import (
	"context"
	"errors"
	"fmt"
	"io"
	"runtime"
	"strings"
	"sync"
	"time"
)

func Scan(parent context.Context, source Source, root string, options ScanOptions) ([]Entry, error) {
	if options.MaxFiles < 0 || options.LinesPerFile <= 0 || options.LinesPerFile > MaxPageRecords || options.MaxFileBytes <= 0 || options.IOWorkers < 0 || options.IOWorkers > MaxWorkers || options.ParseWorkers < 0 || options.ParseWorkers > MaxWorkers || options.MaxResultBytes < 0 {
		return nil, errors.New("invalid scan limits")
	}
	if err := prepareCache(options.Cache); err != nil {
		return nil, err
	}
	ctx, cancel := context.WithCancel(parent)
	defer cancel()
	resultLimit := options.MaxResultBytes
	if resultLimit == 0 {
		resultLimit = DefaultResultBytes
	}
	ioWorkers, parseWorkers := options.IOWorkers, options.ParseWorkers
	if ioWorkers == 0 {
		ioWorkers = DefaultIOWorkers
	}
	if parseWorkers == 0 {
		parseWorkers = min(runtime.GOMAXPROCS(0), 8)
	}
	var metrics scanMetrics
	stopProgress := func() {}
	if options.OnProgress != nil {
		stop, done := make(chan struct{}), make(chan struct{})
		go func() {
			defer close(done)
			options.OnProgress(metrics.snapshot(root))
			ticker := time.NewTicker(progressInterval)
			defer ticker.Stop()
			for {
				select {
				case <-ticker.C:
					options.OnProgress(metrics.snapshot(root))
				case <-stop:
					return
				}
			}
		}()
		stopProgress = func() { close(stop); <-done; options.OnProgress(metrics.snapshot(root)) }
	}
	type job struct {
		index int
		file  File
	}
	type rawBatch struct {
		job   job
		lines []string
		err   error
	}
	type result struct {
		index   int
		entries []Entry
		err     error
	}
	jobs := make(chan job, ioWorkers*2)
	raw := make(chan rawBatch)
	results := make(chan result)
	walkDone := make(chan error, 1)
	go func() {
		defer close(jobs)
		accepted := 0
		err := source.Walk(ctx, root, func(file File) error {
			if err := ctx.Err(); err != nil {
				return err
			}
			metrics.discovered.Add(1)
			if file.Size <= 0 || file.Size > options.MaxFileBytes || !LooksLikeLog(file.Path) {
				return nil
			}
			if options.MaxFiles > 0 && accepted == options.MaxFiles {
				return nil
			}
			metrics.total.Add(1)
			select {
			case jobs <- job{index: accepted, file: file}:
				accepted++
				return nil
			case <-ctx.Done():
				return ctx.Err()
			}
		}, func(p ScanProgress) {
			if metrics.total.Load() == 0 {
				path := p.Path
				metrics.path.Store(&path)
			}
		})
		metrics.discoveryDone.Store(true)
		walkDone <- err
	}()
	var readers sync.WaitGroup
	for range ioWorkers {
		readers.Add(1)
		go func() {
			defer readers.Done()
			buffer := make([]byte, tailBlockBytes)
			for job := range jobs {
				path := job.file.Path
				metrics.path.Store(&path)
				lines, err := readLines(ctx, source, job.file, options, buffer, &metrics)
				raw <- rawBatch{job: job, lines: lines, err: err}
			}
		}()
	}
	go func() { readers.Wait(); close(raw) }()
	var parsers sync.WaitGroup
	for range parseWorkers {
		parsers.Add(1)
		go func() {
			defer parsers.Done()
			for batch := range raw {
				var entries []Entry
				err := batch.err
				if err == nil {
					entries = make([]Entry, 0, len(batch.lines))
					for _, line := range batch.lines {
						if err = ctx.Err(); err != nil {
							entries = nil
							break
						}
						if strings.TrimSpace(line) != "" {
							entries = append(entries, ParseLine(batch.job.file.Path, line))
						}
					}
				}
				metrics.current.Add(1)
				metrics.entries.Add(int64(len(entries)))
				if err != nil {
					metrics.failed.Add(1)
				}
				results <- result{index: batch.job.index, entries: entries, err: err}
			}
		}()
	}
	go func() { parsers.Wait(); close(results) }()
	var ordered [][]Entry
	var failures []error
	failedFiles, totalEntries := 0, 0
	var resultBytes int64
	limited := false
	for item := range results {
		if limited {
			continue
		}
		var batchBytes int64
		for _, entry := range item.entries {
			batchBytes += int64(len(entry.Raw) + len(entry.Message) + len(entry.File) + len(entry.Time) + len(entry.Level) + 128)
		}
		if batchBytes > resultLimit-resultBytes {
			limited = true
			failures = append(failures, ErrResultLimit)
			cancel()
			continue
		}
		resultBytes += batchBytes
		totalEntries += len(item.entries)
		for len(ordered) <= item.index {
			ordered = append(ordered, nil)
		}
		ordered[item.index] = item.entries
		if item.err != nil {
			failedFiles++
			if failedFiles <= maxErrorSamples {
				failures = append(failures, item.err)
			}
		}
	}
	if err := <-walkDone; err != nil {
		failures = append(failures, fmt.Errorf("walk logs: %w", err))
	}
	stopProgress()
	entries := make([]Entry, 0, totalEntries)
	for _, batch := range ordered {
		entries = append(entries, batch...)
	}
	if err := parent.Err(); err != nil {
		failures = append(failures, err)
	}
	if failedFiles > maxErrorSamples {
		failures = append(failures, fmt.Errorf("%d additional file failures", failedFiles-maxErrorSamples))
	}
	return entries, errors.Join(failures...)
}

func readLines(ctx context.Context, source Source, file File, options ScanOptions, buffer []byte, metrics *scanMetrics) ([]string, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	r, err := source.Open(ctx, file.Path)
	if err != nil {
		return nil, &FileError{Path: file.Path, Operation: "open", Err: err}
	}
	reader := &countedReaderAt{ctx: ctx, reader: r, bytes: &metrics.bytes}
	var lines []string
	switch {
	case file.Format == FormatJSON && options.Cache.Directory != "":
		var hit bool
		lines, hit, err = cachedJSONTail(ctx, reader, file, options)
		if hit {
			metrics.cacheHits.Add(1)
		}
	case file.Format == FormatJSON:
		lines, err = ReadJSONTail(io.NewSectionReader(reader, 0, file.Size), options.LinesPerFile)
	default:
		lines, err = readTailAt(ctx, reader, file.Size, options.LinesPerFile, buffer)
	}
	err = errors.Join(err, r.Close())
	if err != nil {
		return nil, &FileError{Path: file.Path, Operation: "read", Err: err}
	}
	return lines, nil
}
