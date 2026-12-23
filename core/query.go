package core

import (
	"context"
	"sort"
	"strings"
	"time"
)

type Query struct {
	Text          string
	Level         string
	File          string
	CaseSensitive bool
}

type matcher struct {
	text          string
	file          string
	level         string
	caseSensitive bool
}

func newMatcher(query Query) matcher {
	m := matcher{text: query.Text, file: query.File, level: strings.ToUpper(query.Level), caseSensitive: query.CaseSensitive}
	if m.level == "WARNING" {
		m.level = "WARN"
	}
	if m.level == "CRITICAL" {
		m.level = "CRIT"
	}
	if !m.caseSensitive {
		m.text = strings.ToLower(m.text)
		m.file = strings.ToLower(m.file)
	}
	return m
}

func (m matcher) contains(text, needle string) bool {
	if !m.caseSensitive {
		text = strings.ToLower(text)
	}
	return strings.Contains(text, needle)
}

func (m matcher) match(entry Entry) bool {
	if m.level != "" && entry.Level != m.level {
		return false
	}
	if m.file != "" && !m.contains(entry.File, m.file) {
		return false
	}
	return m.text == "" || m.contains(entry.Raw, m.text) || m.contains(entry.File, m.text)
}

func Filter(ctx context.Context, entries []Entry, query Query) ([]int, error) {
	m := newMatcher(query)
	indices := make([]int, 0, len(entries))
	for i, entry := range entries {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		if m.match(entry) {
			indices = append(indices, i)
		}
	}
	return indices, nil
}

func SortByTime(entries []Entry) {
	type timedEntry struct {
		entry Entry
		time  time.Time
		valid bool
	}
	ordered := make([]timedEntry, len(entries))
	for i, entry := range entries {
		timestamp, valid := parseTimestamp(entry.Time)
		ordered[i] = timedEntry{entry: entry, time: timestamp, valid: valid}
	}
	sort.SliceStable(ordered, func(i, j int) bool {
		if ordered[i].valid != ordered[j].valid {
			return ordered[i].valid
		}
		return ordered[i].time.Before(ordered[j].time)
	})
	for i := range ordered {
		entries[i] = ordered[i].entry
	}
}

func parseTimestamp(value string) (time.Time, bool) {
	if value == "" {
		return time.Time{}, false
	}
	for _, layout := range []string{time.RFC3339Nano, "2006-01-02 15:04:05Z07:00", "2006-01-02 15:04:05", "2006-01-02T15:04:05", "15:04:05"} {
		if timestamp, err := time.Parse(layout, value); err == nil {
			return timestamp, true
		}
	}
	return time.Time{}, false
}
