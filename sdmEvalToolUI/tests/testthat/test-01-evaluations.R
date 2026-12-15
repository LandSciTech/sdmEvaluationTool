# Test evals_extract() ----------------------------------------------------
test_that("evals_extract() parses JSON", {
  e <- evals_extract(test_evaluation_body())

  expect_s3_class(e, "data.frame")
  expect_equal(nrow(e), 7)
  expect_named(
    e,
    c("question_id", "label", "values", "response", "abandoned"),
    ignore.order = TRUE
  )

  expect_snapshot_value(e$response, style = "json2")
})

# Test evals_answered() ---------------------------------------------------

test_that("evals_answered() counts questions correctly", {
  a <- test_evaluation_body() |>
    evals_extract() |>
    evals_answered()

  expect_s3_class(a, "data.frame")
  expect_equal(a, data.frame(n_q = 6, n_q_complete = 3))
  expect_equal(nrow(a), 1)
  expect_named(a, c("n_q", "n_q_complete"), ignore.order = TRUE)

  a <- test_evaluation_body("model_fit_a") |>
    evals_extract() |>
    evals_answered()

  expect_s3_class(a, "data.frame")
  expect_equal(a, data.frame(n_q = 3, n_q_complete = 1))

  a <- test_evaluation_body("model_fit_b") |>
    evals_extract() |>
    evals_answered()

  expect_s3_class(a, "data.frame")
  expect_equal(a, data.frame(n_q = 6, n_q_complete = 2))
})

test_that("evals_answered() handles none answered", {
  a <- data.frame(
    question_id = c("Q1_1_0", "Q2_2_0", "Q3_3_0"),
    response = I(list(NULL, NULL, NULL))
  ) |>
    evals_answered()

  expect_equal(a, data.frame(n_q = 3, n_q_complete = 0))
})

test_that("evals_answered() handles empty data", {
  a <- data.frame(
    question_id = character(0),
    response = I(list())
  ) |>
    evals_answered()

  expect_equal(a, data.frame(n_q = 0, n_q_complete = 0))
})

test_that("evals_answered() counts only truthy responses", {
  a <- data.frame(
    question_id = c("Q1_1_0", "Q2_2_0", "Q3_3_0", "Q4_4_0", "Q5_5_0", "Q6_6_0"),
    response = I(list("Yes", "", 0, FALSE, 1, "answer"))
  ) |>
    evals_answered()

  expect_equal(a, data.frame(n_q = 6, n_q_complete = 5))
})

# Test check_q_mismatch() ------------------------------------------------

test_that("check_q_mismatch() accepts matching values", {
  expect_silent(check_q_mismatch(c(1, 1, 2, 10, 6), c(1, 1, 2, 10, 6)))
  expect_silent(check_q_mismatch(c(10, 7, 1), c(10, NA, NA)))
  expect_silent(check_q_mismatch(c(5, 5, 5), c(5, 5, 5)))
})

test_that("check_q_mismatch() handles NA values correctly", {
  expect_silent(check_q_mismatch(c(10, 11, 1), c(10, NA, NA)))
  expect_silent(check_q_mismatch(c(1, 2, 3), c(NA, NA, NA)))
  expect_silent(check_q_mismatch(c(5, 5), c(NA, 5)))
})

test_that("check_q_mismatch() errors on mismatched values", {
  expect_error(
    check_q_mismatch(c(10, 11, 1), c(10, 10, NA)),
    "Mismatch between evaluated and deployed questions"
  )
  expect_error(
    check_q_mismatch(c(1, 2, 3), c(2, 2, 3)),
    "Mismatch between evaluated and deployed questions"
  )
  expect_error(
    check_q_mismatch(c(5, 5, 5), c(5, 6, 5)),
    "Mismatch between evaluated and deployed questions"
  )
})

test_that("check_q_mismatch() handles edge cases", {
  expect_silent(check_q_mismatch(integer(0), integer(0)))
  expect_silent(check_q_mismatch(c(1), c(1)))
  expect_silent(check_q_mismatch(c(1), c(NA)))
})


# Test evals_expected() ---------------------------------------------------
test_that("evals_expected()", {
  local_test_db()

  expect_silent(e <- evals_expected("deployment1", "testuser"))
  expect_s3_class(e, "data.frame")

  # Include model-level compoenents
  expect_true("ALL" %in% e$species_id)

  # Include app-level components for each 'species'
  expect_true("app" %in% e$component_id)
  expect_equal(sum(e$component_id %in% "app"), dplyr::n_distinct(e$species_id))
})
# Test evals_details() ----------------------------------------------------

test_that("evals_details()", {
  local_test_db()

  expect_silent(e <- evals_details("deployment1", "testuser"))
  expect_s3_class(e, "data.frame")

  # Include model-level compoenents
  expect_true("ALL" %in% e$species_id)

  # Include abandoned
  expect_true("abandoned" %in% names(e))
})

# save_evaluations / read_evaluations ---------------------------------------
test_that("save/read evaluations", {
  local_test_db()

  testthat::local_mocked_bindings(
    prep_materials = function(...) {
      data.frame(
        metadata_id = character(),
        element = character(),
        value = character()
      )
    }
  )
  inputs <- test_inputs(deployment_id = "deployment1", user_id = "testuser")

  # Expect circularity from questions to saved answers and back to loaded answers
  expect_silent(q0 <- do.call(prep_questions, inputs))
  expect_silent(a <- test_input_evals(q0))

  expect_silent(save_evaluations(q0, a, user_id = "testuser"))

  expect_silent(
    q1 <- do.call(prep_questions, inputs) |>
      evals_list()
  )

  expect_equal(a, q1)

  # Check that empty spatial also works
  #   Empty spatial responses are normalized to empty strings when reloaded
  empty_id <- stringr::str_subset(names(a), "5_0-Comment$")
  a[empty_id] <- list(NULL)

  expect_silent(save_evaluations(q0, a, user_id = "testuser"))
  q1 <- do.call(prep_questions, inputs) |>
    evals_list()

  expect_equal(q1[[empty_id]], "")
})

test_that("prep_questions() deals with apostrophes", {
  # Interactive Testing
  #
  # testthat::with_mocked_bindings(
  #   fetch_questions = \(d, c) test_qs,
  #   .package = "sdmEvalToolUI",
  #   code = shiny::runApp(test_page_predictions())
  # )

  #shinytest2::record_test(test_page_predictions()) # find other problems

  # Process for mocking a shinytest2
  # - https://github.com/rstudio/shinytest2/issues/371
  app <- shinytest2::AppDriver$new(
    function() {
      sdmEvalToolCore::sdmevaltool_options(
        base = testthat::test_path("../../../misc/sdm_evaluation_results")
      )

      test_qs <- sdmEvalToolCore::default_questions
      test_qs <- test_qs[test_qs$component == "spatial_prediction", ]
      test_qs$english[1] <- "Identify 'areas' on the map."
      test_qs$english[2] <- "Identify areas' on the map."
      test_qs$english[4] <- "Identify areas’ on the map."

      testthat::with_mocked_bindings(
        fetch_questions = function(d, c) test_qs,
        code = shiny::runApp(test_page_predictions(), test.mode = TRUE)
      )
    },
    name = "test",
    timeout = 30000
  )

  on.exit(app$stop())
  app$set_window_size(width = 1619, height = 993)
  app$wait_for_idle()
  app$expect_values()
})
