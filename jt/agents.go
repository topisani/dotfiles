package main

import (
	"bytes"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"

	"github.com/spf13/cobra"

	"jt/internal/core"
)

func nextCmd() *cobra.Command {
	var o core.NextOpts
	var explain bool
	c := group("run", &cobra.Command{
		Use:   "next [focus...]",
		Short: "what to work on: ready tasks by priority, clear of in-flight scope",
		Long: `The selection rule as a command: ready tasks by priority, skipping any whose scope
overlaps a doing task. Prints JSONL without bodies. --disjoint also keeps picks from
overlapping each other, for parallel dispatch. --explain adds the skipped tasks
and why to stderr.`,
		RunE: func(_ *cobra.Command, args []string) error {
			b, err := repo.Load()
			if err != nil {
				return err
			}
			o.Focus = strings.Join(args, " ")
			picks, skipped := b.Next(o)
			for _, t := range picks {
				if err := printJSON(t.Brief()); err != nil {
					return err
				}
			}
			if len(picks) == 0 {
				fmt.Fprintln(os.Stderr, "jt: nothing ready")
			}
			if explain {
				for _, s := range skipped {
					fmt.Fprintf(os.Stderr, "jt: skipped %s: %s\n", s.ID, s.Reason)
				}
			}
			return nil
		},
	})
	c.Flags().IntVarP(&o.Limit, "limit", "n", 0, "at most this many")
	c.Flags().BoolVar(&o.Disjoint, "disjoint", false, "picks must not overlap each other")
	c.Flags().BoolVar(&explain, "explain", false, "report skipped tasks on stderr")
	return c
}

// Ref is how the working rules name the task: its id when there's one.
func (d briefData) Ref() string {
	if len(d.Tasks) == 1 {
		return d.Tasks[0].ID
	}
	return "<id>"
}

type briefData struct {
	Tasks  []*core.Task
	Lane   string
	Dir    string
	Base   string
	Verify string
	Full   string // jt.verify-full
	Rules  string // the text of jt.brief
}

func briefCmd() *cobra.Command {
	var lane, base string
	c := group("run", &cobra.Command{
		Use:   "brief <id>...",
		Short: "a complete worker prompt: the tasks plus how to work them",
		Long: `Print a complete prompt for a worker. An orchestrator can hand a subagent just
"cd <lane> && jt brief <id>, then follow it" and never hold the task body or the
working rules in its own context. --lane names a workspace (created if needed).

The text of the file jt.brief names (a path in the repo, read from the commit the
task will build on) is added as the project's rules, which win over the generic
ones.`,
		Args:              cobra.MinimumNArgs(1),
		ValidArgsFunction: completeTasks,
		RunE: func(_ *cobra.Command, args []string) error {
			b, err := repo.Load()
			if err != nil {
				return err
			}
			d := briefData{Base: base, Verify: repo.Config("jt.verify"), Full: repo.Config("jt.verify-full")}
			if d.Rules, err = repo.ProjectBrief(base); err != nil {
				return err
			}
			for _, q := range args {
				t, err := b.Resolve(q)
				if err != nil {
					return err
				}
				d.Tasks = append(d.Tasks, t)
			}
			if lane != "" {
				path, _, err := repo.Lane(lane)
				if err != nil {
					return err
				}
				d.Lane, d.Dir = lane, path
			}
			return briefTemplate.Execute(os.Stdout, d)
		},
	})
	c.Flags().StringVar(&lane, "lane", "", "workspace the worker runs in")
	c.Flags().StringVar(&base, "base", "", "workspace or revision whose tip to build on (default jt.base)")
	return c
}

func checkCmd() *cobra.Command {
	return group("run", &cobra.Command{
		Use:   "check",
		Short: "board consistency: orphaned claims, conflicts, divergence. Exit 1 on errors",
		Args:  cobra.NoArgs,
		RunE: func(*cobra.Command, []string) error {
			b, err := repo.Load()
			if err != nil {
				return err
			}
			ps := b.Check()
			if jsonOut {
				for _, p := range ps {
					if err := printJSON(p); err != nil {
						return err
					}
				}
			} else if len(ps) == 0 {
				fmt.Println("jt: board is consistent")
			} else {
				for _, p := range ps {
					fmt.Printf("%s %s %s: %s\n", p.Level, idStr(p.ID), p.Kind, p.Detail)
				}
			}
			if core.HasErrors(ps) {
				return exitError{1}
			}
			return nil
		},
	})
}

func reapCmd() *cobra.Command {
	var here bool
	c := group("run", &cobra.Command{
		Use:   "reap [id...]",
		Short: "recover abandoned claims: first time back to todo, second time blocked",
		Long: `Recover tasks left doing by workers that are gone. With no ids: tasks no workspace
is on (--here adds this workspace's @, when you know no worker is live in it). Tasks
on another workspace's @ are left alone. A second leak of the same task blocks it
for a person, since a third worker won't fix whatever's wrong. Exit 2 if any did.`,
		ValidArgsFunction: completeTasks,
		RunE: func(_ *cobra.Command, args []string) error {
			got, err := repo.Reap(args, here)
			if err != nil {
				return err
			}
			escalated := false
			for _, r := range got {
				escalated = escalated || r.Action == "escalated"
				if jsonOut {
					printJSON(r)
				} else {
					fmt.Printf("jt: %s %s\n", r.ID, r.Action)
				}
			}
			if escalated {
				return exitError{2}
			}
			return nil
		},
	})
	c.Flags().BoolVar(&here, "here", false, "include this workspace's @")
	return c
}

func laneCmd() *cobra.Command {
	var free int
	c := group("run", &cobra.Command{
		Use:   "lane <name> | --free N",
		Short: "print a worker workspace's path, creating it if needed; --free: N idle pool lanes",
		Long: `Print the path of a named workspace, creating it under jt.lane-dir (default
$XDG_DATA_HOME/jt/lanes/<repo>) if needed and running jt.setup there once (set
with: jj config set --repo jt.setup "<cmd>"). Workers run in a lane so "jt start"
never seizes the @ someone else works from.

--free N prints N pool lane names (w1, w2, ...) no active task holds, existing
ones first: a reused lane keeps its setup and build, a new one pays for both.`,
		Args: func(c *cobra.Command, args []string) error {
			if free > 0 {
				return cobra.NoArgs(c, args)
			}
			return cobra.ExactArgs(1)(c, args)
		},
		RunE: func(_ *cobra.Command, args []string) error {
			if free > 0 {
				b, err := repo.Load()
				if err != nil {
					return err
				}
				names := b.FreeLanes(free)
				if jsonOut {
					return printJSON(names)
				}
				fmt.Println(strings.Join(names, "\n"))
				return nil
			}
			path, created, err := repo.Lane(args[0])
			if err != nil {
				return err
			}
			if jsonOut {
				return printJSON(map[string]any{"path": path, "created": created})
			}
			fmt.Println(path)
			return nil
		},
	})
	c.Flags().IntVar(&free, "free", 0, "print this many idle pool lane names")
	return c
}

func landCmd() *cobra.Command {
	var into string
	var force, all bool
	c := group("run", &cobra.Command{
		Use:   "land <id>... | --all",
		Short: "move finished tasks from a lane into a workspace's line",
		Long: `Insert finished tasks just before a workspace's @, in the order given (--all: every
finished task not yet there, parents first), so they join that line and its tip
advances. The worker's own commits under and over a task in its lane (not other
tasks) come with it. Prints the new tip and any conflicted commits; stops with exit
1 at the first conflict. Clean is only textual, so run "jt verify" afterwards.

If jt.land is set, that command does the moving: it runs at the workspace root with
the change id as its last argument and JT_INTO naming the target workspace, and
must leave the change an ancestor of that workspace's @. "jt land" inside it does
jt's own rebase, so it can wrap that.

If jt.verify-full is set, it then runs on the new tip in the background, in a
workspace of its own (jt-full). "jt status" shows the result; a failure is filed as
a P0 task.`,
		ValidArgsFunction: completeTasks,
		RunE: func(_ *cobra.Command, args []string) error {
			if all {
				ids, err := repo.Unlanded(into)
				if err != nil {
					return err
				}
				if len(ids) == 0 {
					fmt.Println("jt: nothing to land")
				}
				args = ids
			} else if len(args) == 0 {
				return errors.New("land what? give ids, or --all")
			}
			landed := ""
			var err error
			for _, id := range args {
				var res *core.Result
				res, err = repo.Land(id, into, force)
				if err == nil && res.Landed && res.Task != nil {
					landed = res.Task.ID
				}
				if err = report(res, err); err != nil {
					break
				}
			}
			// Also when a later one was refused: what landed before it still needs
			// the check. Once, on the final tip, not per task.
			if landed != "" && !core.Landing() && repo.Config("jt.verify-full") != "" {
				if ferr := startFull(into, landed); ferr != nil {
					fmt.Fprintf(os.Stderr, "jt: warning: landed, but the full check didn't start: %v\n", ferr)
				}
			}
			return err
		},
	})
	c.Flags().StringVar(&into, "into", "default", "target workspace")
	c.Flags().BoolVar(&force, "force", false, "land an unfinished task")
	c.Flags().BoolVar(&all, "all", false, "every finished task not yet in the line")
	return c
}

// startFull queues the full check on the landed tip and starts a process for it
// that outlives this one and its terminal.
func startFull(into, landed string) error {
	run, err := repo.QueueFull(into, landed)
	if err != nil {
		return err
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	cmd := exec.Command(exe, fullRunName)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		return err
	}
	if jsonOut {
		return printJSON(map[string]any{"verify_full": run})
	}
	fmt.Printf("jt: full check started in the background on %s; `jt status` shows the result\n", run.ID)
	return cmd.Process.Release()
}

const fullRunName = "verify-full-run"

// fullRunCmd is the background process startFull starts.
func fullRunCmd() *cobra.Command {
	return group("run", &cobra.Command{
		Use:    fullRunName,
		Short:  "run queued full checks (started by jt land)",
		Hidden: true,
		Args:   cobra.NoArgs,
		RunE:   func(*cobra.Command, []string) error { return repo.RunFull() },
	})
}

func promoteCmd() *cobra.Command {
	return group("run", &cobra.Command{
		Use:   "promote [revision]",
		Short: "move the jt.main bookmark to a commit that passed the full check",
		Long: `Move the bookmark jt.main names to the latest commit that passed jt.verify-full, or
to the given revision if that one passed. A rewritten message (jt strip) keeps the
pass; changed files lose it. Never moves the bookmark backwards, and never pushes.`,
		Args: cobra.MaximumNArgs(1),
		RunE: func(_ *cobra.Command, args []string) error {
			note, err := repo.Promote(strings.Join(args, ""))
			return report(&core.Result{Note: note}, err)
		},
	})
}

// ---------------------------------------------------------------- install

var markerRE = regexp.MustCompile(`(?ms)^# >>> jt tasks.*?^# <<< jt tasks <<<\n?`)

// upsertBlock replaces the marked block where it sits, or appends one: a block
// moved by hand stays where it was put.
func upsertBlock(path, block string) error {
	data, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	var out string
	if loc := markerRE.FindIndex(data); loc != nil {
		out = string(data[:loc[0]]) + block + string(data[loc[1]:])
	} else {
		rest := strings.TrimRight(string(data), "\n")
		if rest != "" {
			rest += "\n\n"
		}
		out = rest + block
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, []byte(out), 0o644)
}

const blockOpen = "# >>> jt tasks — managed by `jt install --jjui`, edits here will be overwritten >>>\n"
const blockClose = "# <<< jt tasks <<<\n"

func installCmd() *cobra.Command {
	var dir string
	var dry, jjui bool
	c := group("run", &cobra.Command{
		Use:         "install",
		Short:       "write the /jt:* slash commands, shell completions, and (--jjui) jjui actions",
		Args:        cobra.NoArgs,
		Annotations: map[string]string{"norepo": "1"},
		RunE: func(c *cobra.Command, _ []string) error {
			home, _ := os.UserHomeDir()
			env := func(k, def string) string {
				if v := os.Getenv(k); v != "" {
					return v
				}
				return def
			}
			if dir == "" {
				dir = env("JT_CLAUDE_DIR", filepath.Join(home, ".claude", "commands", "jt"))
			}
			zsh := filepath.Join(env("JT_ZSH_DIR", filepath.Join(home, ".local", "share", "zsh", "site-functions")), "_jt")
			fish := filepath.Join(env("JT_FISH_DIR", filepath.Join(home, ".config", "fish", "completions")), "jt.fish")
			bash := filepath.Join(env("JT_BASH_DIR", filepath.Join(home, ".local", "share", "bash-completion", "completions")), "jt")
			jjuiCfg := filepath.Join(env("JJUI_CONFIG_DIR", filepath.Join(home, ".config", "jjui")), "config.toml")
			if dry {
				fmt.Printf("slash commands → %s: %s.md\nremoved: %s.md\ncompletions: %s %s %s\n", dir, strings.Join(slashCommands, ".md "),
					strings.Join(obsoleteCommands, ".md "), zsh, fish, bash)
				if jjui {
					fmt.Printf("jjui actions → %s\n", jjuiCfg)
				}
				return nil
			}
			if err := os.MkdirAll(dir, 0o755); err != nil {
				return err
			}
			for _, n := range slashCommands {
				if err := os.WriteFile(filepath.Join(dir, n+".md"), []byte(asset("commands/"+n+".md")), 0o644); err != nil {
					return err
				}
				fmt.Printf("wrote %s/%s.md  → /jt:%s\n", dir, n, n)
			}
			for _, n := range obsoleteCommands {
				if os.Remove(filepath.Join(dir, n+".md")) == nil {
					fmt.Printf("removed %s/%s.md\n", dir, n)
				}
			}
			root := c.Root()
			for path, gen := range map[string]func(*bytes.Buffer) error{
				zsh:  func(b *bytes.Buffer) error { return root.GenZshCompletion(b) },
				fish: func(b *bytes.Buffer) error { return root.GenFishCompletion(b, true) },
				bash: func(b *bytes.Buffer) error { return root.GenBashCompletionV2(b, true) },
			} {
				var buf bytes.Buffer
				if err := gen(&buf); err != nil {
					return err
				}
				os.MkdirAll(filepath.Dir(path), 0o755)
				if err := os.WriteFile(path, buf.Bytes(), 0o644); err != nil {
					return err
				}
				fmt.Printf("wrote %s\n", path)
			}
			if jjui {
				block := blockOpen + "# Task-aware log template — see `jt list --tree` for the same view in the shell.\n" +
					"[revisions]\ntemplate = '''\n" + assetTemplate() + "'''\n\n" + asset("jjui_actions.toml") + blockClose
				if err := upsertBlock(jjuiCfg, block); err != nil {
					return err
				}
				fmt.Printf("wrote jjui template + actions to %s\n", jjuiCfg)
				cfg := filepath.Join(home, ".config", "jj", "config.toml")
				if out, err := exec.Command("jj", "config", "path", "--user").Output(); err == nil {
					cfg = strings.TrimSpace(string(out))
				}
				if err := upsertBlock(cfg, blockOpen+asset("jjcolors.toml")+blockClose); err != nil {
					return err
				}
				fmt.Printf("wrote task colours to %s\n", cfg)
			}
			fmt.Println("\nRestart Claude Code (or start a new session) to pick up the commands.")
			return nil
		},
	})
	c.Flags().StringVar(&dir, "dir", "", "Claude commands dir")
	c.Flags().BoolVar(&jjui, "jjui", false, "also write jjui actions and jj colours")
	c.Flags().BoolVarP(&dry, "dry-run", "n", false, "show what would be written")
	return c
}
