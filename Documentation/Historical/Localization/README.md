# Localization: how it came to be

How keys are looked up in the languages TUI ships. Each story has the record of its decisions below it (see the [Historical README](../README.md) for the arrangement).

| Story | In short |
|---|---|
| [Which language a key is read in](<Which language a key is read in.md>) | Keys are looked up language by language, through the languages the user prefers, up to the first TUI ships (A14, decided 2026-10-05).  |
| [Script, region and the C locale](<Script, region and the C locale.md>) | A key is read under a language's full tag, then its bare one (`pt-BR`, `pt`), and Traditional Chinese is not Simplified (O-06 (a), 2026-11-21); `LC_ALL=C` means English (O-07 (b), 2026-11-21). |
| [Why a title's `String` twin is generic](<Why a title's String twin is generic.md>) | A control's `String` initialiser beside its `LocalizedStringKey` one is disfavoured and generic over `StringProtocol`: from Swift 6.3 a concrete `String` wins a literal back, call site by call site (measured on 6.2.4 and 6.3.3). Text removed from the compatibility guide's §4a on 2026-12-26 and restored here on 2026-12-27. |
