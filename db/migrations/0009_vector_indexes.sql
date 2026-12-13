-- 0009_vector_indexes.sql
-- Module: M7 (move to db/migrations/ when you start M7)
-- Purpose: approximate nearest-neighbour index (pgvector 1.0.0 HNSW)
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M7] SECTION 1: HNSW index
-- NEED:   A partial HNSW index for cosine distance on current rows only:
--         WHERE upper_inf(valid_period) AND upper_inf(recorded_period).
-- READ:   https://github.com/pgvector/pgvector (HNSW, partial indexes, iterative scans)
-- ASK:    Which operator class matches <=>?
--         In pgvector 1.0.0, iterative index scans are enabled by default for HNSW.
--         What changes if Azure is still running pgvector 0.8.7 (where iterative scans are opt-in)?
-- DONE:   db/tests/t07_vectors.sql passes and EXPLAIN on recall_semantic.sql shows the HNSW index.
-- ============================================================
CREATE INDEX IF NOT EXISTS record_emb_hnsw
  ON memory.record USING hnsw (embedding vector_cosine_ops)
  WITH (m = 16, ef_construction = 64)
  WHERE upper_inf(valid_period)
    AND upper_inf(recorded_period)
    AND embedding IS NOT NULL;
