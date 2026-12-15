test_that("Evaluations deal with apostrophes", {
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
        code = shiny::runApp(
          test_mod_evaluations("spatial_prediction"),
          test.mode = TRUE
        )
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
