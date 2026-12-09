package core

import (
	"context"
	"strings"
	"testing"
)

func TestLanguages(t *testing.T) {
	for _, code := range []string{LanguageGerman, LanguageEnglish} {
		if !SupportedLanguage(code) {
			t.Errorf("%s must be supported", code)
		}
		if LanguageName(code) == "" || LanguageStyle(code) == genericStyle || NotFoundText(code) == "" {
			t.Errorf("%s: entry incomplete", code)
		}
		// Every supported language names every type of every module in
		// its own words (no fallback to English, no code).
		for _, module := range Modules() {
			for _, typ := range AllowedTypes(module) {
				if name, ok := typeNames[code][module][typ]; !ok || name == "" || name == typ {
					t.Errorf("%s: no name for %s/%s", code, module, typ)
				}
			}
		}
	}
	for _, code := range []string{"", "fr", "DE", "de-AT"} {
		if SupportedLanguage(code) {
			t.Errorf("%q must not be supported (only lower-case base codes)", code)
		}
	}
	if !SupportedLanguage(DefaultLanguage) || !SupportedLanguage(FallbackLanguage) {
		t.Error("default and fallback must be supported")
	}
}

func TestNotFoundText(t *testing.T) {
	// German stays exactly as before: older APKs show it as it is.
	if got := NotFoundText("de"); got != "Dazu finde ich nichts in deinen Dokumenten." {
		t.Errorf("de = %q", got)
	}
	if got := NotFoundText("en"); got != "I can't find anything about that in your documents." {
		t.Errorf("en = %q", got)
	}
	if NotFoundText("fr") != NotFoundText("en") {
		t.Error("an unknown language must give the English sentence")
	}
	// No references: BuildAnswer would otherwise count it as an answer.
	for _, code := range []string{"de", "en"} {
		if strings.ContainsAny(NotFoundText(code), "[]") {
			t.Errorf("%s: fixed sentence contains brackets", code)
		}
	}
}

func TestLanguageStyle(t *testing.T) {
	if !strings.Contains(LanguageStyle("de"), "„du“") || !strings.Contains(LanguageStyle("de"), "14.10.2026") {
		t.Errorf("de: %q", LanguageStyle("de"))
	}
	if !strings.Contains(LanguageStyle("en"), "14 October 2026") {
		t.Errorf("en: %q", LanguageStyle("en"))
	}
	if LanguageStyle("fr") != genericStyle || LanguageName("fr") != "English" {
		t.Error("unknown language: generic style, English name")
	}
	if TypeNameExample("de") == "" || TypeNameExample("en") != "" || TypeNameExample("fr") != "" {
		t.Error("type example only for German")
	}
}

func TestLanguageContext(t *testing.T) {
	if got := LanguageOf(context.Background()); got != DefaultLanguage {
		t.Errorf("without language: %q, want %q", got, DefaultLanguage)
	}
	ctx := WithLanguage(context.Background(), "en")
	if got := LanguageOf(ctx); got != "en" {
		t.Errorf("= %q", got)
	}
	if got := LanguageOf(WithLanguage(context.Background(), "")); got != DefaultLanguage {
		t.Errorf("empty language: %q", got)
	}
}
