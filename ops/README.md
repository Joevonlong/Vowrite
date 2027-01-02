# Vowrite Operations Center (ops/)

This directory is the **management, maintenance, and release process directory** for the Vowrite project. It is not packaged into the software.

## Maintainer entry points

- [Process](PROCESS.md), [release preparation](RELEASE.md), [signing](SIGNING.md) and [release checklist](CHECKLIST_RELEASE.md)
- [Security checks](CHECKLIST_SECURITY.md), [testing](../TESTING.md) and [reviews](../REVIEW.md)
- [Model watcher](MODEL_UPDATE_PLAYBOOK.md), [website](WEBSITE.md) and [release readiness](ROADMAP.md)
- [Operations scripts](scripts/) include release preparation, beta packaging, testing, scans and cleanup. [Repository scripts](../scripts/) include publication, parity, resource and website checks. [Mac build](../VowriteMac/build.sh) launches the local app.

## Principles

1. **Before every release**, complete `CHECKLIST_RELEASE.md`
2. **Before every security-related change**, complete `CHECKLIST_SECURITY.md`
3. **Version numbers and changelogs** follow the standards in `VERSIONING.md`
4. Keep release preparation separate from authorized publication. See [versioning](VERSIONING.md).
