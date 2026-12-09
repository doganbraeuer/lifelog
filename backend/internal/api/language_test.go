package api

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"lifelog/backend/internal/core"
)

func TestLanguageFrom(t *testing.T) {
	cases := map[string]string{
		// No header: German, older APKs send none.
		"":    "de",
		"   ": "de",
		// Base language only, any case, - or _.
		"de":    "de",
		"en":    "en",
		"de-AT": "de",
		"en-GB": "en",
		"EN-us": "en",
		"de_CH": "de",
		" en ":  "en",
		// Lists: the first supported base language wins, in list order.
		"de-AT,de;q=0.9,en;q=0.8": "de",
		"fr-FR,fr;q=0.9,en;q=0.8": "en",
		"fr, de":                  "de",
		"en;q=0.1, de;q=0.9":      "en",
		// q=0 means "not this one".
		"de;q=0, en":       "en",
		"de;q=0.000,en":    "en",
		"de;Q=0 , en-GB":   "en",
		"de;q=0.5,en":      "de",
		"de;level=1;q=0,x": "en",
		// Nothing supported: English.
		"fr":           "en",
		"*":            "en",
		"tr-TR":        "en",
		",,;":          "en",
		"Deutsch":      "en",
		"de;q=0":       "en",
		"zz-de, de-zz": "de",
	}
	for header, want := range cases {
		if got := LanguageFrom(header); got != want {
			t.Errorf("LanguageFrom(%q) = %q, want %q", header, got, want)
		}
	}
}

// The middleware puts the language into the context of every request.
func TestWithLanguage(t *testing.T) {
	var got string
	h := withLanguage(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got = core.LanguageOf(r.Context())
	}))
	for _, c := range []struct {
		headers []string
		want    string
	}{
		{nil, "de"},
		{[]string{"en-GB"}, "en"},
		{[]string{"fr", "de-AT"}, "de"}, // two header lines are one list
		{[]string{"fr"}, "en"},
	} {
		r := httptest.NewRequest(http.MethodGet, "/api/v1/entries", nil)
		for _, v := range c.headers {
			r.Header.Add("Accept-Language", v)
		}
		h.ServeHTTP(httptest.NewRecorder(), r)
		if got != c.want {
			t.Errorf("%v → %q, want %q", c.headers, got, c.want)
		}
	}
}
