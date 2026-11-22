---
name: web-design-guidelines
description: Interface/UX/a11y compliance audit only (fetches live Web Interface Guidelines each run). Not React code performance (see vercel-react-best-practices) nor new visual creation (see frontend-design).
metadata:
  author: vercel
  version: "1.0.0"
  license-url: https://github.com/vercel-labs/agent-skills/blob/main/LICENSE
  copyright: "Copyright (c) Vercel, Inc. — vendored, see NOTICE at repo root"
  argument-hint: <file-or-pattern>
disable-model-invocation: true
---

# Web Interface Guidelines

Review files for compliance with Web Interface Guidelines.

## How It Works

1. Fetch the latest guidelines from the source URL below
2. Read the specified files (or prompt user for files/pattern)
3. Check against all rules in the fetched guidelines
4. Output findings in the terse `file:line` format

## Guidelines Source

Fetch fresh guidelines before each review:

```
https://raw.githubusercontent.com/vercel-labs/web-interface-guidelines/main/command.md
```

Use WebFetch to retrieve the latest rules. The fetched content contains all the rules and output format instructions.

## Usage

When a user provides a file or pattern argument:
1. Fetch guidelines from the source URL above
2. Read the specified files
3. Apply all rules from the fetched guidelines
4. Output findings using the format specified in the guidelines

If no files specified, ask the user which files to review.
