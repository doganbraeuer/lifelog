package api

import (
	"net/http"
	"strings"

	"lifelog/backend/internal/core"
)

// LanguageFrom turns the header Accept-Language into the language of the
// request (docs/API.md, "Language of a request"):
//
//   - no header (or only spaces) → core.DefaultLanguage ("de"): older APKs
//     send none and expect German,
//   - only the base language counts: "de-AT" → "de", "en_GB" → "en",
//     upper or lower case alike,
//   - in a list ("de-AT,de;q=0.9,en;q=0.8") the first supported base
//     language wins, in the order of the list. The app sends one language;
//     the order is what a client means, so the q-values are not sorted.
//     Only q=0 ("not this one", RFC 9110) is skipped,
//   - nothing supported ("fr", "*", rubbish) → core.FallbackLanguage
//     ("en").
func LanguageFrom(header string) string {
	if strings.TrimSpace(header) == "" {
		return core.DefaultLanguage
	}
	for _, item := range strings.Split(header, ",") {
		tag, params, _ := strings.Cut(item, ";")
		if refused(params) {
			continue
		}
		base, _, _ := strings.Cut(strings.TrimSpace(tag), "-")
		base, _, _ = strings.Cut(base, "_")
		base = strings.ToLower(base)
		if core.SupportedLanguage(base) {
			return base
		}
	}
	return core.FallbackLanguage
}

// refused reports whether the parameters of a list item say q=0 ("q=0",
// "q=0.0", "q=0.000").
func refused(params string) bool {
	for _, p := range strings.Split(params, ";") {
		name, value, ok := strings.Cut(strings.TrimSpace(p), "=")
		if !ok || !strings.EqualFold(strings.TrimSpace(name), "q") {
			continue
		}
		value = strings.TrimSpace(value)
		if value == "0" || strings.Trim(value, "0") == "." {
			return true
		}
	}
	return false
}

// withLanguage puts the language of every request into its context
// (core.WithLanguage). Handlers and services read it with core.LanguageOf,
// so the header is evaluated at exactly one place. Several
// Accept-Language lines count as one list, in their order.
func withLanguage(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		lang := LanguageFrom(strings.Join(r.Header.Values("Accept-Language"), ","))
		next.ServeHTTP(w, r.WithContext(core.WithLanguage(r.Context(), lang)))
	})
}
