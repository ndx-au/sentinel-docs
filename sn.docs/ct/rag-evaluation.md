---
title: "RAG retrieval evaluation"
description: "Built-in AI is on hold. This page records retrieval tests that remain in the repository."
type: Guide
tags: [ai, rag]
status: draft
---

<!-- ndx-ste-mode: description -->

# RAG retrieval evaluation

Built-in AI is on hold.
Sentinel will not release `sn.ai`, `sn.memory`, or `sn.rag`.
The functions remain in this repository.
Do not use them for new flows.

The sections below record retrieval tests that remain.
They are not the path for a new flow.
Live PG-backed eval against a running SRE is optional. **CI gates on embedded fixtures** in `internal/rag/testdata/retrieval_eval_fixtures.json`.

The architecture record is [`specs/agentic-ai.md`](https://github.com/ndx-au/sentinel/blob/main/specs/agentic-ai.md).
The held operator page is the [Agentic AI operator guide](/agentic-ai-operator).

---

## CI regression gate

Run from the harness repo root:

```bash
go test ./internal/rag -count=1
```

Named regression test (same thresholds as `TestEmbeddedRetrievalFixturesMeetBenchmarks`):

```bash
go test ./internal/rag -count=1 -run TestRetrievalEvalRegression
```

### Thresholds

Defined in `internal/rag/evaluation_test.go`:

| Metric | Minimum | Meaning |
|--------|---------|---------|
| `pass_rate` | `1.0` | Every fixture passes top-1 + required-document checks |
| `top1_accuracy` | `1.0` | Expected top document ranks first |
| `mean_reciprocal_rank` | `1.0` | MRR across all fixtures |

A failing run indicates retrieval ranking regression in hybrid RRF, lexical, or modality-scoped cases. Update fixtures intentionally when changing fusion behavior. Do not lower thresholds without recording rationale in `.progress/`.

### Fixture harness

| Artifact | Role |
|----------|------|
| `internal/rag/evaluation.go` | `EvaluateEmbeddedRetrievalFixtures`, `EvaluateRetrievalFixtures` |
| `internal/rag/testdata/retrieval_eval_fixtures.json` | Golden lexical + semantic result sets per query |
| `internal/rag/evaluation_test.go` | `TestRetrievalEvalRegression` + configuration embedding checks |

Fixtures supply ranked lexical and semantic `SearchResult` slices. Tests assert the fused and filtered results. The tests need no live embedding API or PostgreSQL.

---

## Dashboard summary

The RAG overview (`GET /rag/overview` through dashboard `/rag`) includes an `evaluation` object from `EvaluateEmbeddedRetrievalFixtures`:

| Field | Description |
|-------|-------------|
| `source` | `"embedded_golden_fixtures"` |
| `fixture_count` | Number of benchmark cases |
| `passed_count` | Cases that passed |
| `pass_rate` | `passed_count / fixture_count` |
| `top1_accuracy` | Fraction with correct top document |
| `mean_reciprocal_rank` | Average reciprocal rank of expected top doc |
| `config` | Active embedding/chunk configuration snapshot |
| `cases[]` | Per-fixture `passed`, `top_document`, `missing_documents`, `reciprocal_rank` |

API coverage: `go test ./internal/api -run RagOverview` (see `internal/api/rag_handlers_test.go`).

---

## Tool-loop error golden fixtures

AI tool-loop failure classes (`not_found`, `timeout`, `runtime`) are documented separately:

- Fixtures: `internal/ai/testdata/tool_loop_error_fixtures.json`.
- CI: `go test ./internal/ai -count=1 -run TestToolLoopErrorGoldenFixtures`.
- Lua API: [Lua API — Tool-loop error classes](/lua-api#tool-loop-error-classes).

---

## Optional live smoke (SRE runtime)

Fixture CI does not require a running harness. To validate RAG against a real SRE (PostgreSQL + embeddings configured in `.sentinel/config.json`):

```bash
./build.sh
sentinel harness start -p /path/to/sre
```

Windows-only alternative: `./build.ps1` then `.\sentinel.exe harness start -p /path/to/sre`.

Example local target (sibling of the harness repo): `$SRE` or `/home/$USER/sre/test` with kits `sn.roadmap-fixtures`, `sn.core-rag`, `sn.eg-rag-chat`. Run `sn-roadmap-fixtures:rag_guard_smoke` or inspect `/rag` overview evaluation panel.

If PG or embedding providers are not configured, skip live smoke — fixture CI remains the release gate.

---

## Related docs

- [Lua API — RAG (`sn.rag`)](/lua-api#rag-snrag).
- [Agentic AI operator guide](/agentic-ai-operator).
- [Agentic AI spec](https://github.com/ndx-au/sentinel/blob/main/specs/agentic-ai.md).
