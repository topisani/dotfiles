package main

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestContextHook(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_STATE_HOME", filepath.Join(dir, "state"))
	t.Setenv("JT_HANDBACK_TOKENS", "100000")
	os.MkdirAll(filepath.Join(dir, "s", "subagents"), 0o755)
	agent := func(id, prompt string, ctx int) {
		line := func(n int) string {
			return `{"type":"assistant","message":{"usage":{"input_tokens":2,"cache_read_input_tokens":` + strconv.Itoa(n) + `,"cache_creation_input_tokens":0}}}` + "\n"
		}
		body := `{"type":"user","message":{"content":"` + prompt + `"}}` + "\n" + line(1000) + line(ctx)
		os.WriteFile(filepath.Join(dir, "s", "subagents", "agent-"+id+".jsonl"), []byte(body), 0o644)
	}
	in := func(id string) string {
		return contextHook(strings.NewReader(`{"transcript_path":"` + filepath.Join(dir, "s.jsonl") + `","agent_id":"` + id + `"}`))
	}
	agent("w", "Run `jt brief x --lane w1` and follow it.", 120000)
	agent("small", "Run `jt brief x --lane w1` and follow it.", 90000)
	agent("other", "Review this diff.", 300000)
	if msg := in("w"); !strings.Contains(msg, "~120k") {
		t.Errorf("worker past the size: %q", msg)
	}
	if msg := in("w"); msg != "" {
		t.Errorf("repeated at the same level: %q", msg)
	}
	if in("small") != "" || in("other") != "" || in("") != "" {
		t.Error("told an agent under the size, or not a jt worker")
	}
}
