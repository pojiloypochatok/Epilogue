package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sync"

	"log-explorer/core"
)

type request struct {
	ID         int
	Method     string
	Target     target
	Path       string
	Scan       scanLimits
	Query      core.Query
	ByTime     bool
	Descending bool
	Limit      int
	Offset     int64
}

type event struct {
	ID       int       `json:"id"`
	Result   *result   `json:"result,omitempty"`
	Progress *progress `json:"progress,omitempty"`
	Error    string    `json:"error,omitempty"`
	Canceled bool      `json:"canceled,omitempty"`
}

func main() {
	if err := serve(os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func serve(input io.Reader, output io.Writer) (err error) {
	cache, err := os.UserCacheDir()
	if err != nil {
		return err
	}
	state := session{cache: filepath.Join(cache, "LogFinder")}
	defer func() { err = errors.Join(err, state.reset()) }()

	decoder, encoder := json.NewDecoder(input), json.NewEncoder(output)
	var outputMu sync.Mutex
	send := func(message event) {
		outputMu.Lock()
		defer outputMu.Unlock()
		if err := encoder.Encode(message); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	}

	var mu sync.Mutex
	var cancel context.CancelFunc
	var activeID int
	var workers sync.WaitGroup
	for {
		var req request
		if err := decoder.Decode(&req); err != nil {
			mu.Lock()
			if cancel != nil {
				cancel()
			}
			mu.Unlock()
			workers.Wait()
			if errors.Is(err, io.EOF) {
				return nil
			}
			return err
		}
		mu.Lock()
		if req.Method == "cancel" {
			if cancel != nil && req.ID == activeID {
				cancel()
			}
			mu.Unlock()
			continue
		}
		if cancel != nil {
			mu.Unlock()
			send(event{ID: req.ID, Error: "another operation is running"})
			continue
		}
		ctx, stop := context.WithCancel(context.Background())
		cancel, activeID = stop, req.ID
		workers.Add(1)
		mu.Unlock()

		go func(req request) {
			defer workers.Done()
			defer stop()
			result, err := state.run(ctx, req, func(update progress) {
				send(event{ID: req.ID, Progress: &update})
			})
			mu.Lock()
			response := event{ID: req.ID, Result: &result}
			if err != nil {
				response.Error = err.Error()
				response.Canceled = ctx.Err() != nil
			}
			cancel = nil
			mu.Unlock()
			send(response)
		}(req)
	}
}
