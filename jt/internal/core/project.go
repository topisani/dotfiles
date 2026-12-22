package core

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"syscall"
	"time"
	"unicode"
)

// Per-repo settings, all optional, read from the repo's jj config:
//
//	jt.brief        file whose text `jt brief` appends as the project's rules
//	jt.base         default base for start, new and tip: a workspace or a revision
//	jt.land         command that lands a change in place of jt's own rebase
//	jt.verify-full  the slow, whole check, run in the background after landing
//	jt.main         bookmark `jt promote` moves to a commit that passed it

// ProjectBrief is the text of jt.brief, "" if unset. It's read from the commit the
// task will start on, not the working copy: a pooled lane still holds the tree
// of its last task until `jt start`, so its copy may be out of date.
func (r Repo) ProjectBrief(base string) (string, error) {
	path := r.Config("jt.brief")
	if path == "" {
		return "", nil
	}
	if filepath.IsAbs(path) {
		data, err := os.ReadFile(path)
		return strings.TrimSpace(string(data)), err
	}
	if err := r.Snapshot(); err != nil {
		return "", err
	}
	tip, err := r.Tip(base)
	if err != nil {
		return "", err
	}
	quoted, _ := json.Marshal(filepath.ToSlash(filepath.Clean(path)))
	if out, err := r.read("file", "show", "-r", tip, "root-file:"+string(quoted)); err == nil {
		return strings.TrimSpace(out), nil
	}
	// Not committed there yet: the working copy's is the only one.
	root, err := r.Root()
	if err != nil {
		return "", err
	}
	data, err := os.ReadFile(filepath.Join(root, path))
	if err != nil {
		return "", fmt.Errorf("jt.brief: %s is neither in %s nor in this workspace: %w", path, tip, err)
	}
	return strings.TrimSpace(string(data)), nil
}

// landingEnv is set for the jt.land command. A `jt land` inside it does jt's own
// rebase, so the command can wrap that rather than replace it.
const landingEnv = "JT_LANDING"

// Landing reports whether this process runs inside a jt.land command.
func Landing() bool { return os.Getenv(landingEnv) != "" }

// landCommand runs jt.land with the change id as its last argument, at the
// workspace root, and returns the end of its output.
func (r Repo) landCommand(command, id, into string) (string, error) {
	root, err := r.Root()
	if err != nil {
		return "", err
	}
	cmd := exec.Command("sh", "-c", command+` "$@"`, "sh", id)
	cmd.Dir = root
	cmd.Env = append(os.Environ(), landingEnv+"=1", "JT_INTO="+into)
	out, err := cmd.CombinedOutput()
	tail := cleanTail(string(out), 30)
	if err != nil {
		return "", fmt.Errorf("jt.land failed for %s (%w): %s\n%s", id, err, command, tail)
	}
	return tail, nil
}

// ---------------------------------------------------------------- full check

// Full check states. Interrupted is derived on reading: the state says it's
// running, but its process is gone.
const (
	FullQueued      = "queued"
	FullRunning     = "running"
	FullPassed      = "passed"
	FullFailed      = "failed"
	FullError       = "error" // couldn't be run at all, which says nothing about the code
	FullInterrupted = "interrupted"
)

// FullRun is one run of jt.verify-full.
type FullRun struct {
	Status   string    `json:"status"`
	ID       string    `json:"id"`     // short change id
	Change   string    `json:"change"` // full change id
	Commit   string    `json:"commit"`
	Summary  string    `json:"summary"`
	Command  string    `json:"command"`
	Started  time.Time `json:"started"` // when queued, until it runs
	Seconds  int       `json:"seconds,omitempty"`
	Exit     int       `json:"exit,omitempty"`
	Log      string    `json:"log,omitempty"`
	Error    string    `json:"error,omitempty"`
	FiledAs  string    `json:"task,omitempty"` // the P0 task a failure is filed as
	FiledErr string    `json:"task_error,omitempty"`
}

// fullState is kept in the store all workspaces share.
type fullState struct {
	Last    *FullRun  `json:"last,omitempty"`    // running, or the latest result
	Pending *FullRun  `json:"pending,omitempty"` // next up; a newer landing replaces it
	Passed  []FullRun `json:"passed,omitempty"`  // oldest first
}

const maxPasses = 100

func flock(path string, how int) (func(), error) {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), how); err != nil {
		f.Close()
		return nil, err
	}
	return func() { f.Close() }, nil
}

func (r Repo) fullPath(ext string) (string, error) {
	store := r.store()
	if store == "" {
		return "", errors.New("not in a jj repo")
	}
	return filepath.Join(store, "jt-full."+ext), nil
}

func (r Repo) readFull() (*fullState, error) {
	path, err := r.fullPath("json")
	if err != nil {
		return nil, err
	}
	s := &fullState{}
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err == nil {
		err = json.Unmarshal(data, s)
	}
	if err != nil {
		return nil, fmt.Errorf("reading %s: %w", path, err)
	}
	return s, nil
}

// updateFull changes the state under a lock, replacing the file whole so readers
// need none.
func (r Repo) updateFull(change func(*fullState)) error {
	path, err := r.fullPath("json")
	if err != nil {
		return err
	}
	unlock, err := flock(path+".lock", syscall.LOCK_EX)
	if err != nil {
		return err
	}
	defer unlock()
	s, err := r.readFull()
	if err != nil {
		return err
	}
	change(s)
	data, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return err
	}
	if err := os.WriteFile(path+".tmp", data, 0o644); err != nil {
		return err
	}
	return os.Rename(path+".tmp", path)
}

// FullStatus is the latest full check and the one queued behind it, either nil.
func (r Repo) FullStatus() (last, pending *FullRun, err error) {
	// Before the state: a run that ends in between then reads as finished, where
	// the other order would call it interrupted.
	alive := true
	path, err := r.fullPath("run")
	if err != nil {
		return nil, nil, err
	}
	if unlock, e := flock(path, syscall.LOCK_SH|syscall.LOCK_NB); e == nil {
		unlock()
		alive = false
	}
	s, err := r.readFull()
	if err != nil {
		return nil, nil, err
	}
	// A runner needs a moment to take the lock.
	const grace = 10 * time.Second
	for _, run := range []*FullRun{s.Last, s.Pending} {
		if run != nil && !alive && (run.Status == FullRunning || run.Status == FullQueued) && time.Since(run.Started) > grace {
			run.Status = FullInterrupted
		}
	}
	return s.Last, s.Pending, nil
}

// QueueFull asks for a full check of the landed tip of a workspace's line. The
// caller starts the process that runs it (RunFull). landed is the change just
// landed, "" for none: a jt.land command may have left it as the workspace's @.
func (r Repo) QueueFull(into, landed string) (*FullRun, error) {
	command := r.Config("jt.verify-full")
	if command == "" {
		return nil, errors.New(`no full check configured (jj config set --repo jt.verify-full "<cmd>")`)
	}
	if into == "" {
		into = "default"
	}
	set := into + "@-"
	if landed != "" {
		set += " | " + landed
	}
	c, err := r.commit(fmt.Sprintf("latest(heads(%s))", set))
	if err != nil {
		return nil, err
	}
	if c == nil {
		return nil, fmt.Errorf("nothing landed in %s's line", into)
	}
	if c.conflict {
		return nil, fmt.Errorf("the landed tip %s has conflicts, so the full check was not started", c.id)
	}
	run := &FullRun{Status: FullQueued, ID: c.id, Change: c.change, Commit: c.commit, Summary: c.summary, Command: command, Started: time.Now()}
	return run, r.updateFull(func(s *fullState) { s.Pending = run })
}

type commitInfo struct {
	id, change, commit, summary string
	conflict                    bool
}

// commit looks up one revision, nil if the set is empty.
func (r Repo) commit(rev string) (*commitInfo, error) {
	out, err := r.read("log", "-r", rev, "--no-graph", "-T",
		`change_id.shortest(8) ++ "\t" ++ change_id ++ "\t" ++ commit_id ++ "\t" ++ if(conflict,"1","0") ++ "\t" ++ description.first_line() ++ "\n"`)
	if err != nil {
		return nil, err
	}
	lines := strings.Split(strings.TrimRight(out, "\n"), "\n")
	if len(lines) > 1 {
		return nil, fmt.Errorf("%s is %d revisions, want one", rev, len(lines))
	}
	p := strings.SplitN(lines[0], "\t", 5)
	if len(p) < 5 {
		return nil, nil
	}
	return &commitInfo{p[0], p[1], p[2], p[4], p[3] == "1"}, nil
}

// RunFull runs queued full checks until none is left. Only one process per repo
// does so at a time; another waits, then finds the queue empty or its own entry.
func (r Repo) RunFull() error {
	path, err := r.fullPath("run")
	if err != nil {
		return err
	}
	unlock, err := flock(path, syscall.LOCK_EX)
	if err != nil {
		return err
	}
	defer unlock()
	for {
		var run *FullRun
		var prevTask string
		err := r.updateFull(func(s *fullState) {
			if s.Pending == nil {
				return
			}
			if s.Last != nil {
				prevTask = s.Last.FiledAs
			}
			run, s.Pending = s.Pending, nil
			run.Status, run.Started = FullRunning, time.Now()
			run.FiledAs = prevTask // kept through errors, so a later failure still finds it
			s.Last = run
		})
		if err != nil || run == nil {
			return err
		}
		tail, err := r.runFull(run)
		switch {
		case err != nil:
			run.Status, run.Error = FullError, err.Error()
		case run.Status == FullFailed:
			if id, err := r.fileFailure(run, prevTask, tail); err != nil {
				run.FiledErr = err.Error()
			} else {
				run.FiledAs = id
			}
		}
		if run.Status == FullPassed {
			run.FiledAs = ""
		}
		err = r.updateFull(func(s *fullState) {
			s.Last = run
			if run.Status == FullPassed {
				s.Passed = append(s.Passed, *run)
				s.Passed = s.Passed[max(0, len(s.Passed)-maxPasses):]
			}
		})
		if err != nil {
			return err
		}
	}
}

// fullWorkspace is where the full check runs: its own workspace, so neither the
// user's files nor a worker's edits are in the tree, and nothing changes it midway.
const fullWorkspace = "jt-full"

// runFull runs one check, setting its outcome and returning a failure's tail.
func (r Repo) runFull(run *FullRun) (tail string, err error) {
	path, created, err := r.Lane(fullWorkspace)
	if err != nil {
		if created { // half set up: start over next time
			r.run("", "workspace", "forget", fullWorkspace)
			os.RemoveAll(path)
		}
		return "", err
	}
	ws := Repo{Dir: path}
	// Drop what the last run left in tracked paths; its then empty commit goes
	// away as `jj new` leaves it.
	if _, err := ws.run("", "restore", "--quiet"); err != nil {
		return "", err
	}
	if _, err := ws.run("", "new", run.Commit, "--quiet"); err != nil {
		return "", err
	}
	dir := StateDir("verify-full")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	run.Log = filepath.Join(dir, time.Now().Format("20060102-150405.000")+".log")
	f, err := os.Create(run.Log)
	if err != nil {
		return "", err
	}
	defer f.Close()
	if err := r.updateFull(func(s *fullState) { s.Last = run }); err != nil {
		return "", err
	}
	cmd := exec.Command("sh", "-c", run.Command)
	cmd.Dir = path
	cmd.Env = append(os.Environ(), verifyingEnv+"=1")
	cmd.Stdout, cmd.Stderr = f, f
	start := time.Now()
	runErr := cmd.Run()
	run.Seconds = int(time.Since(start).Seconds())
	pruneLogs(dir, 50)
	if runErr == nil {
		run.Status = FullPassed
		return "", nil
	}
	var ee *exec.ExitError
	if !errors.As(runErr, &ee) {
		return "", runErr
	}
	run.Status, run.Exit = FullFailed, ee.ExitCode()
	return cleanTail(tailFile(run.Log, 30), 30), nil
}

// fileFailure files a failed full check as a P0 task on the commit it tested. If
// the last failure's task is still open this goes there as a note: every landing
// on a broken line fails, and one task each would send as many workers after one
// bug.
func (r Repo) fileFailure(run *FullRun, prev, tail string) (string, error) {
	// Indented, so no line of the output can read as a trailer or section marker.
	text := fmt.Sprintf("The full check failed on %s (%s), commit %.12s: `%s`, exit %d", run.ID, run.Summary, run.Commit, run.Command, run.Exit)
	if tail == "" {
		text += ", with no output."
	} else {
		text += fmt.Sprintf(".\n\nEnd of %s:\n\n    %s", run.Log, strings.ReplaceAll(tail, "\n", "\n    "))
	}
	if prev != "" {
		b, err := r.Load()
		if err != nil {
			return "", err
		}
		if t := b.ByID[prev]; t != nil && !Finished(t.Status) {
			_, err := r.Set(prev, [][2]string{{"note", text}})
			return prev, err
		}
	}
	summary := []rune(fmt.Sprintf("Full check failed on %s: %s", run.ID, run.Summary))
	if len(summary) > MaxSummary {
		summary = append(summary[:MaxSummary-1], '…')
	}
	// The tested commit may have been rewritten since; its change is what lives on.
	parent := run.Commit
	if c, err := r.commit(fmt.Sprintf("present(change_id(%s))", run.Change)); err == nil && c != nil {
		parent = c.commit
	}
	res, err := r.New(NewOpts{Summary: string(summary), Body: text, Priority: "P0", Parents: []string{parent}})
	if err != nil {
		return "", err
	}
	return res.Task.ID, nil
}

var ansiRE = regexp.MustCompile(`\x1b(\[[0-9;?]*[ -/]*[@-~]|\][^\x07\x1b]*(\x07|\x1b\\)|[()][0-9A-Za-z])`)

// cleanTail is the last n lines of command output, made safe to put in a
// description: no colours or control characters, no endless lines.
func cleanTail(s string, n int) string {
	s = ansiRE.ReplaceAllString(strings.ToValidUTF8(s, "?"), "")
	lines := strings.Split(strings.TrimSpace(strings.ReplaceAll(s, "\r\n", "\n")), "\n")
	lines = lines[max(0, len(lines)-n):]
	for i, l := range lines {
		l = l[strings.LastIndexByte(strings.TrimRight(l, "\r"), '\r')+1:] // a progress line's final state
		l = strings.Map(func(c rune) rune {
			if c != '\t' && unicode.IsControl(c) {
				return -1
			}
			return c
		}, l)
		if rs := []rune(l); len(rs) > 500 {
			l = string(rs[:500]) + "…"
		}
		lines[i] = strings.TrimRight(l, " \t")
	}
	return strings.Join(lines, "\n")
}

// ---------------------------------------------------------------- promote

// Promote moves the jt.main bookmark to a commit that passed jt.verify-full: rev,
// or the latest that passed. It never pushes, and never moves it backwards.
//
// A pass counts for the change as long as its tree is the one that was tested, so
// rewriting its message (`jt strip`) or something under it doesn't lose the pass.
func (r Repo) Promote(rev string) (string, error) {
	name := r.Config("jt.main")
	if name == "" {
		return "", errors.New("no bookmark configured (jj config set --repo jt.main <bookmark>)")
	}
	command := r.Config("jt.verify-full")
	if command == "" {
		return "", errors.New("jt.main only moves to a commit that passed jt.verify-full, which isn't set")
	}
	s, err := r.readFull()
	if err != nil {
		return "", err
	}
	var want *commitInfo
	if rev != "" {
		if want, err = r.commit(rev); err != nil {
			return "", err
		}
		if want == nil {
			return "", fmt.Errorf("no such revision '%s'", rev)
		}
	}
	var to *commitInfo
	for _, p := range slices.Backward(s.Passed) {
		if p.Command != command || (want != nil && p.Change != want.change) {
			continue
		}
		c := want
		if c == nil {
			// Gone or divergent: not one to pick unasked.
			if c, err = r.commit(fmt.Sprintf("present(change_id(%s))", p.Change)); err != nil || c == nil {
				continue
			}
		}
		if c.commit == p.Commit || r.sameTree(p.Commit, c.commit) {
			to = c
			break
		}
	}
	if to == nil {
		if want != nil {
			return "", fmt.Errorf("%s hasn't passed the full check as it is now (`jt status` shows the last run)", want.id)
		}
		return "", errors.New("nothing has passed the full check yet (`jt status` shows the last run)")
	}
	quoted, _ := json.Marshal(name)
	at, err := r.read("log", "-r", fmt.Sprintf("%s & ::bookmarks(exact:%s)", to.commit, quoted), "--no-graph", "-T", `"x"`)
	if err != nil {
		return "", err
	}
	if at != "" {
		return fmt.Sprintf("%s already contains %s %s", name, to.id, to.summary), nil
	}
	if _, err := r.run("", "bookmark", "set", name, "-r", to.commit, "--quiet"); err != nil {
		return "", err
	}
	return fmt.Sprintf("%s → %s %s (not pushed)", name, to.id, to.summary), nil
}

// sameTree reports whether two commits hold the same files. A commit jj has
// garbage-collected can't be compared, so it doesn't.
func (r Repo) sameTree(a, b string) bool {
	out, err := r.read("diff", "--from", a, "--to", b, "--summary")
	return err == nil && strings.TrimSpace(out) == ""
}
