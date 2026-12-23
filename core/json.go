package core

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
)

func ReadJSONTail(reader io.Reader, limit int) ([]string, error) {
	if limit <= 0 || limit > MaxPageRecords {
		return nil, errors.New("record limit must be positive")
	}
	ring := lineRing{limit: limit}
	err := walkJSON(reader, func(_, _ int64, value []byte) error { ring.add(string(value)); return nil })
	if err != nil {
		return nil, err
	}
	return ring.lines(), nil
}

type recordReader struct {
	reader    io.Reader
	remaining int64
	supplied  int64
}

func (r *recordReader) Read(p []byte) (int, error) {
	if r.remaining <= 0 {
		var probe [1]byte
		n, err := r.reader.Read(probe[:])
		if n == 0 && err != nil {
			return 0, err
		}
		return 0, fmt.Errorf("JSON record including whitespace exceeds %d bytes", MaxRecordBytes)
	}
	p = p[:min(int64(len(p)), r.remaining)]
	n, err := r.reader.Read(p)
	r.remaining -= int64(n)
	r.supplied += int64(n)
	return n, err
}

func walkJSON(reader io.Reader, emit func(int64, int64, []byte) error) error {
	buffer := bufio.NewReaderSize(reader, tailBlockBytes)
	var skipped int64
	var first byte
	for {
		b, err := buffer.ReadByte()
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
		if b == ' ' || b == '\n' || b == '\r' || b == '\t' {
			skipped++
			continue
		}
		first = b
		if err := buffer.UnreadByte(); err != nil {
			return err
		}
		break
	}
	bounded := &recordReader{reader: buffer, remaining: MaxRecordBytes}
	decoder := json.NewDecoder(bounded)
	resetBudget := func() { bounded.remaining = MaxRecordBytes - (bounded.supplied - decoder.InputOffset()) }
	array := first == '['
	if array {
		if _, err := decoder.Token(); err != nil {
			return err
		}
	}
	var value json.RawMessage
	for {
		resetBudget()
		if array && !decoder.More() {
			if _, err := decoder.Token(); err != nil {
				return err
			}
			resetBudget()
			var extra json.RawMessage
			if err := decoder.Decode(&extra); err != io.EOF {
				if err == nil {
					return errors.New("unexpected value after JSON array")
				}
				return err
			}
			return nil
		}
		err := decoder.Decode(&value)
		if err == io.EOF && !array {
			return nil
		}
		if err != nil {
			return err
		}
		end := skipped + decoder.InputOffset()
		if err := emit(end-int64(len(value)), end, value); err != nil {
			return err
		}
	}
}
