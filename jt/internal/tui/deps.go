package tui

import (
	"fmt"
	"slices"
	"strings"

	"charm.land/bubbles/v2/list"

	"jt/internal/core"
)

// The dependency view is one task and, folded under it, everything it waits on:
// for an epic, its subtasks. It ignores filters and search, since finished work
// is part of the picture.

type focus struct {
	root              string
	backSel, backPath string // the selection esc returns to
}

// root is the task the dependency view is on, "" on the board.
func (m *Model) root() string {
	if len(m.focus) == 0 {
		return ""
	}
	return m.focus[len(m.focus)-1].root
}

func (m *Model) focused() *core.Task {
	if len(m.focus) == 0 {
		return nil
	}
	return m.board.ByID[m.root()]
}

func deps(b *core.Board, t *core.Task) []*core.Task {
	var out []*core.Task
	for _, id := range t.Parents {
		if p := b.ByID[id]; p != nil {
			out = append(out, p)
		}
	}
	return out
}

func ratio(ts []*core.Task) string {
	n := 0
	for _, t := range ts {
		if core.Finished(t.Status) {
			n++
		}
	}
	return fmt.Sprintf("%d/%d", n, len(ts))
}

// allDeps is everything t waits on, however indirectly, each task once.
func allDeps(b *core.Board, t *core.Task) []*core.Task {
	seen := map[string]bool{}
	var out []*core.Task
	var walk func(*core.Task)
	walk = func(t *core.Task) {
		for _, d := range deps(b, t) {
			if !seen[d.ID] {
				seen[d.ID] = true
				out = append(out, d)
				walk(d)
			}
		}
	}
	walk(t)
	return out
}

// depRows lays out the tree under root. Folding is per path, not per task: the
// same task can appear under several others.
func depRows(b *core.Board, root *core.Task, open map[string]bool) []list.Item {
	rows := []list.Item{}
	var walk func(t *core.Task, path string, depth int)
	walk = func(t *core.Task, path string, depth int) {
		kids := deps(b, t)
		r := row{task: t, path: path, prefix: strings.Repeat("  ", depth) + "  "}
		isOpen := depth == 0 || open[path]
		if len(kids) > 0 {
			marker := "▸ "
			if isOpen {
				marker = "▾ "
			}
			r.prefix = strings.Repeat("  ", depth) + marker
			r.progress = ratio(kids)
		}
		rows = append(rows, r)
		if isOpen {
			for _, k := range kids {
				walk(k, path+"/"+k.ID, depth+1)
			}
		}
	}
	walk(root, root.ID, 0)
	return rows
}

// zoom opens the dependency view on the selected task.
func (m *Model) zoom() {
	t := m.current()
	if t == nil || t.ID == m.root() {
		return
	}
	if len(deps(m.board, t)) == 0 {
		m.setFlash(t.ID+" waits on no tasks", false)
		return
	}
	m.focus = append(m.focus, focus{t.ID, m.selected, m.selPath})
	m.selected, m.selPath = t.ID, t.ID
	m.rebuild()
}

func (m *Model) unzoom() {
	f := m.focus[len(m.focus)-1]
	m.focus = m.focus[:len(m.focus)-1]
	m.selected, m.selPath = f.backSel, f.backPath
	m.rebuild()
}

// unfold opens the selected node, or steps into it if it's open already.
func (m *Model) unfold() {
	r, ok := m.list.SelectedItem().(row)
	if !ok || r.progress == "" {
		return
	}
	if r.task.ID == m.root() || m.open[r.path] {
		m.move(1)
		return
	}
	m.open[r.path] = true
	m.rebuild()
}

// fold closes the selected node, or goes to its parent if there's nothing to close.
func (m *Model) fold() {
	r, ok := m.list.SelectedItem().(row)
	if !ok {
		return
	}
	if m.open[r.path] {
		delete(m.open, r.path)
		m.rebuild()
		return
	}
	i := strings.LastIndexByte(r.path, '/')
	if i < 0 {
		return
	}
	if p := slices.IndexFunc(m.list.Items(), func(it list.Item) bool { return it.(row).path == r.path[:i] }); p >= 0 {
		m.list.Select(p)
		m.remember()
	}
}

// crumbs is the path of zooms, in place of the filter bar.
func (m *Model) crumbs() string {
	ids := make([]string, len(m.focus))
	for i, f := range m.focus {
		ids[i] = renderID(f.root)
	}
	line := " " + strings.Join(ids, dimStyle.Render(" › "))
	if t := m.board.ByID[m.root()]; t != nil {
		line += " " + boldStyle.Render(t.Summary)
	}
	return line
}
