library(shinytest2)

# Set data folder for testing
opts <- sdmevaltool_options()

sdmevaltool_options(
  base = testthat::test_path("../../../misc/sdm_evaluation_results/"),
  verbose = 0
)

withr::defer(sdmevaltool_options(opts), envir = testthat::teardown_env())
