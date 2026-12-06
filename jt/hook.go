package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/spf13/cobra"

	"jt/internal/core"
)

// Workers are told to hand back when their context gets long, but they can't see
// its size, and overnight runs showed half of all worker tokens spent past 150k.
// This PostToolUse hook reads the size from the worker's own transcript and says
// so, once at the threshold and again every handbackStep after.
const (
	handbackDefault = 150_000
	handbackStep    = 40_000
)

func hookCmd() *cobra.Command {
	c := group("run", &cobra.Command{
		Use:   "hook",
		Short: "Claude Code hooks (install in settings.json)",
	})
	c.AddCommand(&cobra.Command{
		Use:   "context",
		Short: "PostToolUse: tell a jt worker when its context is past the hand-back size",
		Long: `For a PostToolUse hook in Claude Code's settings.json:
  {"matcher": "*", "hooks": [{"type": "command", "command": "jt hook context"}]}
Only subagents started from "jt brief" are told. JT_HANDBACK_TOKENS sets the size
(default 150000). Never fails the tool call: any error just means no message.`,
		Args:        cobra.NoArgs,
		Annotations: map[string]string{"norepo": "1"},
		RunE: func(*cobra.Command, []string) error {
			if msg := contextHook(os.Stdin); msg != "" {
				return printJSON(map[string]any{"hookSpecificOutput": map[string]string{
					"hookEventName": "PostToolUse", "additionalContext": msg,
				}})
			}
			return nil
		},
	})
	return c
}

func contextHook(in io.Reader) string {
	var h struct {
		TranscriptPath string `json:"transcript_path"`
		AgentID        string `json:"agent_id"`
	}
	if json.NewDecoder(in).Decode(&h) != nil || h.AgentID == "" || h.TranscriptPath == "" {
		return ""
	}
	path := filepath.Join(strings.TrimSuffix(h.TranscriptPath, ".jsonl"), "subagents", "agent-"+h.AgentID+".jsonl")
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	head := make([]byte, 16<<10)
	n, _ := io.ReadFull(f, head)
	if !bytes.Contains(head[:n], []byte("jt brief")) {
		return ""
	}
	size := lastContext(f)
	limit := handbackDefault
	if v, err := strconv.Atoi(os.Getenv("JT_HANDBACK_TOKENS")); err == nil && v > 0 {
		limit = v
	}
	if size < limit {
		return ""
	}
	level := (size - limit) / handbackStep
	state := filepath.Join(core.StateDir("hook"), h.AgentID)
	if old, err := os.ReadFile(state); err == nil {
		if prev, err := strconv.Atoi(string(old)); err == nil && level <= prev {
			return ""
		}
	}
	os.MkdirAll(filepath.Dir(state), 0o755)
	os.WriteFile(state, []byte(strconv.Itoa(level)), 0o644)
	return fmt.Sprintf("jt: your context is ~%dk tokens, past the %dk hand-back size, and every turn re-sends all of it. "+
		"Unless `jt finish` is a few turns away, hand back now: `jt set <id> note=-` with what you learned and what's left, "+
		"`jt set <id> status=todo`, and return. A fresh worker with your notes is cheaper than you continuing.", size/1000, limit/1000)
}

// lastContext is the prompt size of the transcript's last assistant turn.
func lastContext(f *os.File) int {
	st, err := f.Stat()
	if err != nil {
		return 0
	}
	const tail = 512 << 10
	off := max(st.Size()-tail, 0)
	buf := make([]byte, st.Size()-off)
	if _, err := f.ReadAt(buf, off); err != nil && err != io.EOF {
		return 0
	}
	lines := bytes.Split(buf, []byte("\n"))
	for i := len(lines) - 1; i >= 0; i-- {
		if !bytes.Contains(lines[i], []byte(`"usage"`)) {
			continue
		}
		var d struct {
			Message struct {
				Usage struct {
					In     int `json:"input_tokens"`
					Read   int `json:"cache_read_input_tokens"`
					Create int `json:"cache_creation_input_tokens"`
				} `json:"usage"`
			} `json:"message"`
		}
		if json.Unmarshal(lines[i], &d) != nil {
			continue
		}
		u := d.Message.Usage
		if total := u.In + u.Read + u.Create; total > 0 {
			return total
		}
	}
	return 0
}
