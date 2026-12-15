test_that("test_page_model()", {
  # Don't run these tests on the CRAN build servers
  skip_if_no_data()
  # If have problems, use this to troubleshoot errors
  #shinytest2::record_test(test_page_model())

  app <- shinytest2::AppDriver$new(test_page_model, name = "test")
  app$set_window_size(width = 1619, height = 993)
  app$wait_for_idle()
  app$expect_values()
  app$stop()
})

# app <- shinytest2::AppDriver$new(test_page_predictions, name = "test")
# on.exit(app$stop())
# app$set_window_size(width = 1619, height = 993)
# app$wait_for_idle()
# app$expect_values()
