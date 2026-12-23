package store

import (
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"slices"
	"strings"
	"testing"
)

// withoutOwnerCheck: methods of *Store with a parameter userID that are not
// in the list of TestOwnerRequiredEverywhere, each with the reason.
var withoutOwnerCheck = map[string]string{
	"DeleteSessionsOfUser": "sessions belong to the account, they are no user data",
	"DeleteOtherSessions":  "sessions belong to the account, they are no user data",
}

// The list of TestOwnerRequiredEverywhere is written by hand. This test
// reads the source of the package, so a new method cannot be forgotten:
// every method of *Store with a parameter userID must be called in the
// list, or stand in withoutOwnerCheck with a reason.
func TestOwnerRequiredEverywhere_ListIsComplete(t *testing.T) {
	methods := methodsWithUserID(t)
	called := methodsCalledInList(t)
	// Without these controls, a parser that finds nothing would pass.
	if !slices.Contains(methods, "GetEntry") {
		t.Fatalf("GetEntry not found among the methods with userID, the test would prove nothing: %v", methods)
	}
	if !called["GetEntry"] {
		t.Fatalf("GetEntry not found among the calls of the list, the test would prove nothing: %v", called)
	}

	for _, m := range methods {
		_, exception := withoutOwnerCheck[m]
		switch {
		case !called[m] && !exception:
			t.Errorf("%s takes a userID but is not in the list of TestOwnerRequiredEverywhere: add it there", m)
		case called[m] && exception:
			t.Errorf("%s is in the list and in withoutOwnerCheck: remove the exception", m)
		}
	}
	for m, reason := range withoutOwnerCheck {
		if !slices.Contains(methods, m) {
			t.Errorf("withoutOwnerCheck names %s, but *Store has no such method with a userID", m)
		}
		if reason == "" {
			t.Errorf("withoutOwnerCheck: %s has no reason", m)
		}
	}
}

// methodsWithUserID returns the methods of *Store in the package's non-test
// files that have a parameter named userID.
func methodsWithUserID(t *testing.T) []string {
	t.Helper()
	files, err := os.ReadDir(".") // go test runs in the package's folder
	if err != nil {
		t.Fatal(err)
	}
	var methods []string
	for _, f := range files {
		if !strings.HasSuffix(f.Name(), ".go") || strings.HasSuffix(f.Name(), "_test.go") {
			continue
		}
		for _, decl := range parseFile(t, f.Name()).Decls {
			fn, ok := decl.(*ast.FuncDecl)
			if ok && isStoreMethod(fn) && hasParam(fn, "userID") {
				methods = append(methods, fn.Name.Name)
			}
		}
	}
	return methods
}

// methodsCalledInList returns the methods called on s inside the variable
// calls of TestOwnerRequiredEverywhere. The calls count, not the keys of
// the map: a key is free text ("ListSummaries/ready").
func methodsCalledInList(t *testing.T) map[string]bool {
	t.Helper()
	called := map[string]bool{}
	for _, decl := range parseFile(t, "separation_test.go").Decls {
		fn, ok := decl.(*ast.FuncDecl)
		if !ok || fn.Name.Name != "TestOwnerRequiredEverywhere" {
			continue
		}
		ast.Inspect(fn, func(n ast.Node) bool {
			list, ok := n.(*ast.AssignStmt)
			if !ok || len(list.Lhs) != 1 || !isIdent(list.Lhs[0], "calls") {
				return true
			}
			ast.Inspect(list, func(n ast.Node) bool {
				if call, ok := n.(*ast.CallExpr); ok {
					if sel, ok := call.Fun.(*ast.SelectorExpr); ok && isIdent(sel.X, "s") {
						called[sel.Sel.Name] = true
					}
				}
				return true
			})
			return false
		})
	}
	return called
}

func parseFile(t *testing.T, name string) *ast.File {
	t.Helper()
	f, err := parser.ParseFile(token.NewFileSet(), name, nil, parser.SkipObjectResolution)
	if err != nil {
		t.Fatal(err)
	}
	return f
}

// isStoreMethod: a method of Store, with a pointer or a value receiver.
func isStoreMethod(fn *ast.FuncDecl) bool {
	if fn.Recv == nil || len(fn.Recv.List) != 1 {
		return false
	}
	recv := fn.Recv.List[0].Type
	if star, ok := recv.(*ast.StarExpr); ok {
		recv = star.X
	}
	return isIdent(recv, "Store")
}

func hasParam(fn *ast.FuncDecl, name string) bool {
	for _, field := range fn.Type.Params.List {
		for _, p := range field.Names {
			if p.Name == name {
				return true
			}
		}
	}
	return false
}

func isIdent(e ast.Expr, name string) bool {
	id, ok := e.(*ast.Ident)
	return ok && id.Name == name
}
