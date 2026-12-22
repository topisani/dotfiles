package main

import (
	"strings"
	"testing"

	"jt/internal/core"
)

func brief(t *testing.T, d briefData) string {
	t.Helper()
	d.Tasks = []*core.Task{{ID: "abcd", Summary: "s"}}
	var b strings.Builder
	if err := briefTemplate.Execute(&b, d); err != nil {
		t.Fatal(err)
	}
	return b.String()
}

func TestBriefProjectRules(t *testing.T) {
	plain := brief(t, briefData{})
	if strings.Contains(plain, "Project rules") || !strings.HasSuffix(plain, "commit message.\n") {
		t.Errorf("without rules: %q", plain[len(plain)-80:])
	}
	full := brief(t, briefData{Rules: "Use {{tabs}}.", Full: "just all"})
	if !strings.HasSuffix(full, "they win.\n\nUse {{tabs}}.\n") || !strings.Contains(full, "run the full check (`just all`)") {
		t.Error(full)
	}
}

// Building the command tree panics on a flag set up wrong, which breaks every command.
func TestRootCmd(t *testing.T) {
	root := rootCmd()
	for _, args := range [][]string{{"promote"}, {"land"}, {"verify"}, {fullRunName}} {
		if c, _, err := root.Find(args); err != nil || c == root {
			t.Errorf("%v: %v", args, err)
		}
	}
}
