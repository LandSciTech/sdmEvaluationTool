# Test evals_table_prep() ----------------------------------------------------

test_that("evals_table_prep() requires valid user_role", {
  skip_if_no_data()

  expect_error(
    evals_table_prep("holden", "invalid_role", "deployment1"),
    "Overview table only relevant for modelers and evaluators"
  )
})

test_that("evals_table_prep() returns data frame with expected columns", {
  skip_if_no_data()

  # No evaluations (Modeler is not evaluator)
  expect_message(
    e0 <- evals_table_prep("testmodeler", "evaluator", "deployment1"),
    "No access to 'deployment1' for 'testmodeler' in the role of 'evaluator'"
  )
  expect_s3_class(e0, "data.frame")
  expect_equal(nrow(e0), 0)

  # All evaluations (Modeler has all access)
  expect_silent(e1 <- evals_table_prep("testmodeler", "modeler", "deployment1"))
  expect_s3_class(e1, "data.frame")
  expect_gt(nrow(e1), 0)

  # Modeler is not evaluator
  expect_true(!any(e1$evaluation_create_user_name == "Test Modeler"))

  # Have evaluation role
  expect_silent(e2 <- evals_table_prep("testuser", "evaluator", "deployment1"))
  expect_s3_class(e2, "data.frame")
  expect_gt(nrow(e2), 0)
  expect_true(all(e2$evaluation_create_user_name == "Test User"))

  # Modeller has access to evaluations from multiple users
  expect_gt(nrow(e1), nrow(e2))

  expect_named(
    e2,
    c(
      "abandoned",
      "model_abandoned",
      "model_name",
      "evaluation_create_user_name",
      "species_display",
      "component_name",
      "completed",
      "started",
      "n_q_display",
      "n_q",
      "n_q_complete",
      "deployment_id",
      "model_id",
      "species_id"
    ),
    ignore.order = TRUE
  )
})


# Test evals_table() ------------------------------------------------------

test_that("evals_table() returns reactable", {
  skip_if_no_data()

  e <- evals_table_prep("testuser", "evaluator", "deployment1")
  expect_silent(evals_table(e, "evaluator")) |>
    expect_s3_class("reactable")
})

test_that("evals_table() works for evaluator role", {
  skip_if_no_data()

  e <- evals_table_prep("testuser", "evaluator", "deployment1")
  expect_silent(evals_table(e, "evaluator")) |>
    expect_s3_class("reactable")
})

test_that("evals_table() handles empty data", {
  empty_tbl <- data.frame(
    abandoned = logical(0),
    model_abandoned = logical(0),
    evaluation_create_user_name = character(0),
    model_name = character(0),
    species_display = character(0),
    component_name = character(0),
    completed = logical(0),
    started = logical(0),
    n_q_display = character(0),
    n_q = integer(0),
    n_q_complete = integer(0),
    deployment_id = character(0),
    model_id = character(0),
    species_id = character(0)
  )

  expect_silent(evals_table(empty_tbl, "modeler")) |>
    expect_s3_class("reactable")
})
