# Resources

SwiftPM processes this directory as part of VowriteKit. The Mac app must embed the resulting bundle. See [the packaging script](../../../../ops/scripts/embed-kit-resources.sh).

## `providers.json`

[providers.json](providers.json) defines the built-in catalog. Follow the [provider integration guide](../../../../docs/PROVIDER_GUIDE.md) for schema, enum mapping, adapters and tests.

## `Prompts/`

`PromptConfig.effectiveSystemPrompt(mobile:)` combines the bundled base and optional preferences on Mac. The mobile branch uses `ScenePrompt.rules`. Translation has its own template.

- `Prompts/polish.system.md` — base polish prompt (dictation processor identity, language preservation, cleanup rules, smart formatting).
- `Prompts/translate.system.md` — translation template; `{targetLanguageName}` is substituted at request time.

[PromptConfig](../Config/PromptConfig.swift) loads these templates on demand through `VowriteResources.bundle`. A missing or unreadable prompt causes a fatal error. Rebuild after edits and verify the packaged resources. Inspect [SpeculativePolish](../Services/SpeculativePolish.swift) for mode, vocabulary and translation rules.
