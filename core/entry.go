package core

import (
	"encoding/json"
	"path"
	"regexp"
	"strings"
)

var (
	levelRE = regexp.MustCompile(`(?i)\b(trace|debug|info|notice|warn(?:ing)?|error|fatal|panic|crit(?:ical)?)\b`)
	timeRE  = regexp.MustCompile(`\b\d{4}-\d\d-\d\d[T ][0-2]\d:[0-5]\d:[0-6]\d(?:\.\d+)?(?:Z|[+-]\d\d:\d\d)?\b|\b[0-2]\d:[0-5]\d:[0-6]\d(?:\.\d+)?\b`)
)

func LooksLikeLog(p string) bool {
	switch strings.ToLower(path.Ext(p)) {
	case ".log", ".logs", ".txt", ".json", ".jsonl", ".out", ".err":
		return true
	}
	base := strings.ToLower(path.Base(p))
	return strings.Contains(base, "log") || strings.HasSuffix(base, ".1")
}

func FormatForPath(p string) Format {
	if strings.EqualFold(path.Ext(p), ".json") {
		return FormatJSON
	}
	return FormatLines
}

func ParseLine(file, raw string) Entry {
	levelSrc, timeSrc, message := raw, raw, strings.TrimSpace(raw)
	var object map[string]json.RawMessage
	if strings.HasPrefix(message, "{") && json.Unmarshal([]byte(message), &object) == nil {
		levelSrc = jsonField(object, "level", "severity", "lvl", "levelname", "log.level")
		timeSrc = jsonField(object, "time", "timestamp", "ts", "@timestamp", "datetime", "date")
		if value := jsonField(object, "message", "msg", "text", "error"); value != "" {
			message = value
		}
	}
	level := "OTHER"
	if match := levelRE.FindStringSubmatch(levelSrc); len(match) > 1 {
		level = strings.ToUpper(match[1])
		if level == "WARNING" {
			level = "WARN"
		}
		if level == "CRITICAL" {
			level = "CRIT"
		}
	}
	timestamp := ""
	if match := timeRE.FindString(timeSrc); match != "" {
		timestamp = match
	}
	return Entry{Time: timestamp, Level: level, File: file, Message: message, Raw: raw}
}

func jsonField(object map[string]json.RawMessage, keys ...string) string {
	for _, key := range keys {
		if value, ok := object[key]; ok {
			var text string
			if json.Unmarshal(value, &text) == nil {
				return text
			}
			return string(value)
		}
	}
	return ""
}
