package core

import "context"

// Languages of a request (docs/API.md, "Language of a request"). The app
// sends its language in the header Accept-Language; api.LanguageFrom turns
// the header into one of these codes and puts it into the context of the
// request.
//
// The language controls only what the person reads directly: the answer to
// a question, the fixed sentence for "nothing found" and the language hint
// for a transcription. It never changes stored data, codes or the German
// `message` of errors.
const (
	LanguageGerman  = "de"
	LanguageEnglish = "en"

	// DefaultLanguage applies when a request has no Accept-Language at
	// all: older APKs send none and expect German.
	DefaultLanguage = LanguageGerman

	// FallbackLanguage applies when the header names no supported
	// language.
	FallbackLanguage = LanguageEnglish
)

// language describes how the backend writes in one language.
type language struct {
	// name in English, for the prompts ("Answer in German").
	name string
	// style: how to address the person and how to write dates.
	style string
	// notFound: the fixed sentence for "nothing found" (API.md 3.6).
	notFound string
	// typeExample: a wrong word for a document type in this language,
	// "" if there is none. The answer prompt names it as an example.
	typeExample string
}

// languages are the supported languages. A new language needs one entry
// here, type names in typeNames (module.go) and texts in the app.
var languages = map[string]language{
	LanguageGerman: {
		name:        "German",
		style:       "Address the person informally with „du“ („dein“, „deine“), never with „Sie“ or „Ihr“. Write dates the German way (e.g. 14.10.2026).",
		notFound:    "Dazu finde ich nichts in deinen Dokumenten.",
		typeExample: " (not „Laborbericht“ for „Laborbefund“)",
	},
	LanguageEnglish: {
		name:     "English",
		style:    `Address the person directly and informally as "you" ("your"). Write dates the way the app shows them (e.g. Oct 14, 2026).`,
		notFound: "I can't find anything about that in your documents.",
	},
}

// genericStyle is the style for a language without its own entry. Only a
// safety net: LanguageFrom returns supported languages only.
const genericStyle = "Address the person informally. Write dates in the usual local format."

// SupportedLanguage reports whether the backend answers in this language
// (a base language code like "de", lower case).
func SupportedLanguage(code string) bool {
	_, ok := languages[code]
	return ok
}

// lookup returns the entry of a language, or that of FallbackLanguage.
func lookup(code string) language {
	if l, ok := languages[code]; ok {
		return l
	}
	return languages[FallbackLanguage]
}

// LanguageName returns the English name of a language for a prompt
// ("German"). Unknown codes give the name of FallbackLanguage.
func LanguageName(code string) string { return lookup(code).name }

// LanguageStyle returns how to address the person and write dates.
func LanguageStyle(code string) string {
	if l, ok := languages[code]; ok {
		return l.style
	}
	return genericStyle
}

// NotFoundText returns the fixed sentence for "nothing found" in the
// language (API.md 3.6). Unknown codes give the English sentence.
func NotFoundText(code string) string { return lookup(code).notFound }

// TypeNameExample returns a wrong name for a document type as an example
// for the answer prompt, e.g. ` (not „Laborbericht“ for „Laborbefund“)`.
func TypeNameExample(code string) string { return languages[code].typeExample }

// languageKey is the key of the language in a context. An own type, so no
// other package can overwrite the value by accident.
type languageKey struct{}

// WithLanguage returns a context that carries the language of the request.
func WithLanguage(ctx context.Context, code string) context.Context {
	return context.WithValue(ctx, languageKey{}, code)
}

// LanguageOf returns the language of the request. A context without one
// (background work, tests, tools) gives DefaultLanguage, exactly like a
// request without the header.
func LanguageOf(ctx context.Context) string {
	if code, ok := ctx.Value(languageKey{}).(string); ok && code != "" {
		return code
	}
	return DefaultLanguage
}
