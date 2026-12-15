test_that("ui_questions()", {
  skip_if_no_data()

  q <- do.call(prep_questions, test_inputs())
  expect_silent(ui <- ui_questions(q))

  expect_s3_class(ui, "shiny.tag.list")
  expect_true(length(ui) > 0)

  # Expect some popovers
  q <- do.call(
    prep_questions,
    test_inputs(component = "model_summary", deployment_id = "deployment1")
  )
  expect_silent(ui <- ui_questions(q))
  expect_true("popover-contents" %in% unlist(ui))
})

test_that("ui_questions() handles multiple components", {
  skip_if_no_data()
  q <- do.call(prep_questions, test_inputs(c("model_fit", "model_summary")))

  expect_silent(ui <- ui_questions(q))
  expect_s3_class(ui, "shiny.tag.list")
  expect_true(any(stringr::str_detect(unlist(ui), "model_fit")))
  expect_true(any(stringr::str_detect(unlist(ui), "model_summary")))
})

test_that("ui_metadata() omits blank fields", {
  ids <- c(
    paste0("o_utility_", 2:3),
    paste0("d_part_", 1:3),
    paste0("m_estim_", 1:3)
  )
  m <- prep_materials("model_metadata", model_id = "bam_v5_can71")
  m <- m[, c("metadata_id", "element", "value")]
  m <- m[m$metadata_id %in% ids, ]
  expect_silent(
    html <- bslib::page(theme = sdm_theme(), ui_metadata(m)) |> as.character()
  )
  expect_true(stringr::str_detect(html, m$element[2]))

  m$value[2] <- ""
  expect_silent(
    html <- bslib::page(theme = sdm_theme(), ui_metadata(m)) |> as.character()
  )
  expect_false(stringr::str_detect(html, m$element[2]))

  m$value[2] <- NA_character_
  expect_silent(
    html <- bslib::page(theme = sdm_theme(), ui_metadata(m)) |> as.character()
  )
  expect_false(stringr::str_detect(html, m$element[2]))
})
