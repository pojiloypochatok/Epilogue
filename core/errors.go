package core

import (
	"errors"
	"fmt"
)

var (
	ErrResultLimit    = errors.New("scan snapshot memory budget exceeded; use indexed pages or a smaller tail")
	ErrIndexStale     = errors.New("index metadata mismatch; rebuild required")
	ErrSourceChanged  = errors.New("source changed while opening; retry with fresh metadata")
	ErrClosed         = errors.New("document is closed")
	ErrNotRegularFile = errors.New("source is not a regular file")
)

type FileError struct {
	Path      string
	Operation string
	Err       error
}

func (e *FileError) Error() string { return fmt.Sprintf("%s %s: %v", e.Operation, e.Path, e.Err) }
func (e *FileError) Unwrap() error { return e.Err }
