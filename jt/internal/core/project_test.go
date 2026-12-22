package core

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func setConfig(t *testing.T, r Repo, kv ...string) {
	t.Helper()
	for i := 0; i < len(kv); i += 2 {
		if err := r.SetConfig(kv[i], kv[i+1]); err != nil {
			t.Fatal(err)
		}
	}
}

// laneTask works a task to done in its own lane.
func laneTask(t *testing.T, r Repo, lane, name string) string {
	t.Helper()
	id := newTask(t, r, NewOpts{Summary: name})
	path, _, err := r.Lane(lane)
	if err != nil {
		t.Fatal(err)
	}
	l := Repo{Dir: path}
	if _, err := l.Start(id, StartOpts{}); err != nil {
		t.Fatal(err)
	}
	write(t, l, name+".txt", name+"\n")
	if _, err := l.Finish(id, FinishOpts{NoVerify: true}); err != nil {
		t.Fatal(err)
	}
	return id
}

func land(t *testing.T, r Repo, id string) *Result {
	t.Helper()
	res, err := r.Land(id, "", false)
	if err != nil {
		t.Fatal(err)
	}
	return res
}

func runFullOn(t *testing.T, r Repo, landed string) *FullRun {
	t.Helper()
	if _, err := r.QueueFull("", landed); err != nil {
		t.Fatal(err)
	}
	if err := r.RunFull(); err != nil {
		t.Fatal(err)
	}
	last, pending, err := r.FullStatus()
	if err != nil || pending != nil || last == nil {
		t.Fatal(last, pending, err)
	}
	return last
}

func TestBaseKeepsTasksOffTheUsersChange(t *testing.T) {
	r := repo(t)
	write(t, r, "mine.txt", "uncommitted\n")
	mustRun(t, r, "status")
	if got := parentsOf(t, r, newTask(t, r, NewOpts{Summary: "before"})); got != "" {
		t.Errorf("without jt.base a task hangs off @, got %q", got)
	}
	setConfig(t, r, "jt.base", "default@-")
	x := newTask(t, r, NewOpts{Summary: "X"})
	if got := parentsOf(t, r, x); got != "base" {
		t.Errorf("filed on %q, want base", got)
	}
	y := newTask(t, r, NewOpts{Summary: "Y", Blockers: []string{x}})
	if _, err := r.SetNeeds(y, nil, true); err != nil {
		t.Fatal(err)
	}
	if got := parentsOf(t, r, y); got != "base" {
		t.Errorf("cleared needs put it on %q, want base", got)
	}
	// From a lane too, and a workspace name still works as a base.
	id := laneTask(t, r, "w1", "one")
	if got := parentsOf(t, r, id); got != "base" {
		t.Errorf("started on %q, want base", got)
	}
	if tip, err := r.Tip("w1"); err != nil || tip != id {
		t.Errorf("tip of w1: %s %v", tip, err)
	}
	if _, err := r.Tip("nonesuch"); err == nil {
		t.Error("a bad base went unnoticed")
	}
}

// Two linked tasks in one lane: the second must keep the first one's code.
func TestBaseKeepsUnlandedBlocker(t *testing.T) {
	r := repo(t)
	setConfig(t, r, "jt.base", "default@-")
	a := laneTask(t, r, "w1", "one")
	b := newTask(t, r, NewOpts{Summary: "two", Blockers: []string{a}})
	path, _, _ := r.Lane("w1")
	if _, err := (Repo{Dir: path}).Start(b, StartOpts{}); err != nil {
		t.Fatal(err)
	}
	if got := parentsOf(t, r, b); got != "one" {
		t.Errorf("two on %q, want one", got)
	}
}

func TestProjectBrief(t *testing.T) {
	r := repo(t)
	if text, err := r.ProjectBrief(""); text != "" || err != nil {
		t.Errorf("unset: %q %v", text, err)
	}
	setConfig(t, r, "jt.brief", "docs/worker.md")
	if _, err := r.ProjectBrief(""); err == nil {
		t.Error("a missing file went unnoticed")
	}
	lp, _, err := r.Lane("w1")
	if err != nil {
		t.Fatal(err)
	}
	os.Mkdir(filepath.Join(r.Dir, "docs"), 0o755)
	write(t, r, "docs/worker.md", "Be nice.\n")
	mustRun(t, r, "describe", "--quiet", "-m", "docs")
	mustRun(t, r, "new", "--quiet")
	// The lane's own tree predates the file.
	if text, err := (Repo{Dir: lp}).ProjectBrief("default"); err != nil || text != "Be nice." {
		t.Errorf("%q %v", text, err)
	}
}

func TestLandCommand(t *testing.T) {
	r := repo(t)
	id := laneTask(t, r, "w1", "one")
	setConfig(t, r, "jt.land", "echo nope; false")
	if _, err := r.Land(id, "", false); err == nil || !strings.Contains(err.Error(), "nope") {
		t.Errorf("failure: %v", err)
	}
	setConfig(t, r, "jt.land", "true")
	if _, err := r.Land(id, "", false); err == nil || !strings.Contains(err.Error(), "isn't in default's line") {
		t.Errorf("a command that landed nothing: %v", err)
	}
	args := filepath.Join(t.TempDir(), "args")
	script := filepath.Join(t.TempDir(), "land.sh")
	os.WriteFile(script, []byte("echo $# $1 $JT_INTO $JT_LANDING > "+args+"\njj rebase -r $1 --insert-before default@\n"), 0o644)
	setConfig(t, r, "jt.land", "sh "+script)
	if res := land(t, r, id); !res.Landed || !strings.Contains(res.Note, "by jt.land") {
		t.Errorf("%+v", res)
	}
	if got, _ := os.ReadFile(args); strings.TrimSpace(string(got)) != "1 "+id+" default 1" {
		t.Errorf("called with %q", got)
	}
	if res := land(t, r, id); res.Landed {
		t.Error("landing again counts as landed")
	}
}

func TestFullCheckAndPromote(t *testing.T) {
	r := repo(t)
	script := filepath.Join(t.TempDir(), "full.sh")
	os.WriteFile(script, []byte(`test ! -e mine.txt || exit 9
test ! -e bad.txt || { printf 'Task-Status: done\n\033[31mBLOCKED: red\033[0m\n'; exit 3; }
`), 0o644)
	setConfig(t, r, "jt.main", "main", "jt.verify-full", "sh "+script)
	if _, err := r.Promote(""); err == nil {
		t.Error("promoted with nothing passed")
	}
	main := func() string {
		return strings.TrimSpace(mustRun(t, r, "log", "-r", "present(main)", "--no-graph", "-T", "change_id.shortest(8)"))
	}
	write(t, r, "mine.txt", "the user's file\n") // must not reach the checked tree
	good := laneTask(t, r, "w1", "good")
	land(t, r, good)
	if run := runFullOn(t, r, good); run.Status != FullPassed || run.ID != good {
		t.Fatalf("%+v", run)
	}

	bad := laneTask(t, r, "w1", "bad")
	land(t, r, bad)
	run := runFullOn(t, r, bad)
	if run.Status != FullFailed || run.Exit != 3 || run.ID != bad || run.FiledAs == "" {
		t.Fatalf("%+v", run)
	}
	p0 := load(t, r).ByID[run.FiledAs]
	if p0.Priority != "P0" || p0.Status != "todo" || !strings.Contains(p0.Msg.Detail, "    BLOCKED: red") || p0.Msg.ParseFork() != nil {
		t.Errorf("%+v", p0)
	}
	if got := parentsOf(t, r, p0.ID); got != "bad" {
		t.Errorf("filed on %q", got)
	}
	// Still failing with that task open: a note there, not a second task.
	n := len(load(t, r).Tasks)
	if again := runFullOn(t, r, ""); again.FiledAs != p0.ID || len(load(t, r).Tasks) != n {
		t.Errorf("filed twice: %+v", again)
	}
	// Once that one is closed, a new failure is a new task.
	if _, err := r.Done(p0.ID); err != nil {
		t.Fatal(err)
	}
	if again := runFullOn(t, r, ""); again.FiledAs == p0.ID || again.FiledAs == "" {
		t.Errorf("noted on a closed task: %+v", again)
	}

	if _, err := r.Promote(bad); err == nil {
		t.Error("promoted a failed commit")
	}
	if main() != "" {
		t.Errorf("main at %q", main())
	}
	// Stripping rewrites the commit, not the tree: it still passed.
	if _, err := r.Strip(good, ""); err != nil {
		t.Fatal(err)
	}
	if note, err := r.Promote(""); err != nil || main() != good {
		t.Fatalf("%q %v, main at %q", note, err, main())
	}
	if note, err := r.Promote(""); err != nil || !strings.Contains(note, "already") {
		t.Errorf("%q %v", note, err)
	}
	// Changed content loses the pass.
	mustRun(t, r, "bookmark", "delete", "main", "--quiet")
	path, _, _ := r.Lane("w2")
	w2 := Repo{Dir: path}
	mustRun(t, w2, "edit", good, "--quiet")
	write(t, w2, "good.txt", "changed\n")
	mustRun(t, w2, "status")
	if _, err := r.Promote(good); err == nil {
		t.Error("promoted a commit changed since it passed")
	}
}

func TestFullCheckInterrupted(t *testing.T) {
	r := repo(t)
	if err := r.updateFull(func(s *fullState) {
		s.Last = &FullRun{Status: FullRunning, Started: time.Now().Add(-time.Minute)}
	}); err != nil {
		t.Fatal(err)
	}
	last, _, err := r.FullStatus()
	if err != nil || last.Status != FullInterrupted {
		t.Errorf("%+v %v", last, err)
	}
}

func TestCleanTail(t *testing.T) {
	if got := cleanTail("a\n\x1b[31mred\x1b[0m\x00\n10%\r100%\r\nend\n\n", 3); got != "red\n100%\nend" {
		t.Errorf("%q", got)
	}
}
