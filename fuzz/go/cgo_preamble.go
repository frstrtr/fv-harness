// cgo_preamble.go DIR: for every .go file under DIR that imports "C", the preamble cgo itself would read, from the
// Go toolchain's own parser: the import's doc comment, or the import declaration's when it holds that one import
// (cmd/cgo's rule), every comment of that group with its markers removed. One JSON object per import of "C" on
// stdout: {"file": PATH relative to DIR, "preamble": TEXT}. A file the parser cannot read is printed with "error" and
// makes the exit status 1. Built and run by fuzz/run_fuzz.sh with the pinned toolchain, in the build's environment.
package main

import (
	"encoding/json"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

func text(g *ast.CommentGroup) string {
	var b strings.Builder
	for _, c := range g.List {
		t := c.Text
		if strings.HasPrefix(t, "//") {
			b.WriteString(t[2:])
			b.WriteString("\n")
		} else {
			b.WriteString(t[2 : len(t)-2])
		}
	}
	return b.String()
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: cgo_preamble DIR")
		os.Exit(2)
	}
	root := os.Args[1]
	bad := false
	enc := json.NewEncoder(os.Stdout)
	err := filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			bad = true
			return nil
		}
		if d.IsDir() || !strings.HasSuffix(p, ".go") {
			return nil
		}
		rel, _ := filepath.Rel(root, p)
		f, err := parser.ParseFile(token.NewFileSet(), p, nil, parser.ImportsOnly|parser.ParseComments)
		if err != nil {
			enc.Encode(map[string]string{"file": rel, "error": err.Error()})
			bad = true
			return nil
		}
		for _, decl := range f.Decls {
			g, ok := decl.(*ast.GenDecl)
			if !ok || g.Tok != token.IMPORT {
				continue
			}
			for _, s := range g.Specs {
				is, ok := s.(*ast.ImportSpec)
				if !ok {
					continue
				}
				if path, err := strconv.Unquote(is.Path.Value); err != nil || path != "C" {
					continue
				}
				cg := is.Doc
				if cg == nil && len(g.Specs) == 1 {
					cg = g.Doc
				}
				pre := ""
				if cg != nil {
					pre = text(cg)
				}
				enc.Encode(map[string]string{"file": rel, "preamble": pre})
			}
		}
		return nil
	})
	if err != nil || bad {
		os.Exit(1)
	}
}
