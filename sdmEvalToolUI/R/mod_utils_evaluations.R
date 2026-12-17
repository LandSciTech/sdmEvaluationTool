#' Test the evaluations module
#'
#' @param component_id Character. Component to test.
#' @param deployment_id Character. Deployment to test.
#' @param model_id Character. Model to test.
#' @param species_id Character. Species to test.
#' @param user_id Character. User id to test.
#' @param user_role Character. User role to test.
#' @param user_admin Character. User admin role to test.
#'
#' @returns Shiny app
#'
#' @noRd
#' @examplesIf interactive()
#' test_mod_evaluations()
#'
#' # Test use of single quotes
#' test_qs <- sdmEvalToolCore::default_questions
#' test_qs <- test_qs[test_qs$component %in% c("model_fit", "model_summary"), ]
#' test_qs$english[1] <- "Indicate your level of \'concern\' for these things"
#' testthat::with_mocked_bindings(
#'   fetch_questions = \(d, c) test_qs,
#'   code = shiny::runApp(test_page_model())
#' )
#'
#' testthat::with_mocked_bindings(
#'   fetch_questions = \(d, c) test_qs,
#'   code = shiny::runApp(test_mod_evaluations())
#' )
#'
test_mod_evaluations <- function(
  component_id = c("model_fit", "model_summary"),
  deployment_id = "deployment1",
  model_id = "bam_v5_can71",
  species_id = "BBWO",
  user_id = "testuser",
  user_role = "evaluator",
  user_admin = FALSE
) {
  if (testthat::is_testing()) {
    sdmevaltool_options(
      base = testthat::test_path("../../../misc/sdm_evaluation_results")
    )
  }

  opts <- list(
    user_id = user_id,
    user_role = user_role,
    user_admin = user_admin
  )

  ui <- bslib::page_navbar(
    title = "SDM Tool Testing",
    theme = sdm_theme(),
    header = shinyjs::useShinyjs(),
    nav_panel(
      sdm_layout_sidebar(
        sidebar = mod_utils_evaluations_ui(review_width = "50%")
      )
    )
  )

  server <- function(input, output, session) {
    mod_utils_evaluations_server(
      component_id = component_id,
      deployment_id = deployment_id,
      model_id = reactive(model_id),
      species_id = reactive(species_id),
      opts = purrr::map(opts, \(o) reactive(force(o))),
      abandoned = reactiveVal(FALSE),
      unsaved = reactiveVal(FALSE)
    )
  }

  shiny::shinyApp(ui, server, options = list(port = 7405))
}

#' Utility Module 'Evaluations' UI
#'
#' Called by page-level modules to create the Evaluations UI in the right-hand
#' side bar.
#'
#' @param id Shiny module ID
#' @param review_width Character. Starting width of the sidebar.
#' @param level Character. Level of evaluations, "model" or "species".
#'
#' @returns Shiny UI
#'
#' @export

mod_utils_evaluations_ui <- function(
  id = "evaluations",
  review_width = NULL,
  level = "species"
) {
  review_width <- review_width %||% "35%"
  sidebar(
    width = review_width,
    position = "right",
    layout_column_wrap(
      width = NULL,
      fill = FALSE,
      style = css(grid_template_columns = "2fr 1fr"),
      h3("Evaluations"),
      uiOutput(NS(id, "modified"), class = "corner")
    ),
    div(
      if (level == "model") {
        strong("Note: Responses apply to Model across all Species", br())
      },
      style = "margin-top: -15px;"
    ),
    uiOutput(NS(id, "ui_questions"))
  )
}


#' Utility Module 'Evaluations' Server
#'
#' @param id Shiny module ID
#' @param component_id Character. Component ID
#' @param deployment_id Character. Deployment ID
#' @param model_id Character. Model ID
#' @param species_id Character. Species ID
#' @param spatial_ids Character vector. Spatial Ids from subunits to use when
#'   populating spatial evaluation selectizes.
#' @param opts List. Options list of reactives, originates from [sdm_tool()].
#' @param abandoned ReactiveVal indicating whether the evaluation has been
#'   abandoned.
#' @param unsaved ReactiveVal indicating whether any questions are unsaved.
#'
#' @returns Server function for Shiny module
#'
#' @export

mod_utils_evaluations_server <- function(
  id = "evaluations",
  component_id,
  deployment_id,
  model_id,
  species_id,
  spatial_ids = NULL,
  opts,
  abandoned,
  unsaved
) {
  stopifnot(is.reactive(model_id))
  stopifnot(is.reactive(species_id))
  stopifnot(is.reactive(abandoned)) # reactiveVal
  stopifnot(is.reactive(unsaved)) # reactiveVal

  purrr::walk(opts, \(o) stopifnot(is.reactive(o)))

  moduleServer(id, function(input, output, session) {
    # Setup ----------------------------------------------------------
    show_clicked <- reactiveVal()
    saved <- reactiveVal(0)
    spatial_ready <- reactiveVal(FALSE)
    ns <- session$ns

    # Evaluations ----------------------------------------------------
    questions_init <- reactive({
      req(
        opts$user_id(),
        model_id(),
        species_id(),
        !abandoned()
      )

      # Also trigger refresh if values are saved or reset
      saved()
      input$reset

      # Get Questions and any existing Evaluations
      q <- prep_questions(
        component_id = component_id,
        deployment_id = deployment_id,
        model_id = model_id(),
        species_id = species_id(),
        user_id = opts$user_id()
      )

      # If no spatial, it's ready now
      if (!any(q$type %in% "spatial")) {
        spatial_ready(TRUE)
      }

      q
    })

    # Questions UI ---------------------------------------------------------

    output$ui_questions <- renderUI({
      # If abandoned, don't create the inputs, but tell the user how to un-abandon
      if (abandoned()) {
        msg <- tagList(
          strong("This evaluation has been abandoned"),
          br(),
          p(
            "To resume, click on the Red 'X' in the upper right corner and modify your response."
          ),

          p(
            "Note that if you have abandoned the ",
            strong("whole model"),
            "you'll need to select the model alone before clicking on the Red 'X'. You can do this by either"
          ),
          tags$ul(
            tags$li(
              "returning to the overview page click 'Select Model only', or"
            ),
            tags$li(
              "click on the species input and backspace to remove the species."
            )
          )
        )
        return(msg)
      }

      req(questions_init())
      tagList(
        span(
          span("", class = "answer-changed"),
          "Modified (unsaved) response",
          style = "font-size: 90%"
        ),
        ui_questions(questions_init()),
        layout_column_wrap(
          actionButton(inputId = ns("save"), label = "Save Responses"),
          actionButton(inputId = ns("reset"), label = "Reset Responses")
        )
      )
    })

    # Add server side processing for inputs that pre-list the spatial ids
    observe({
      # Note, we don't want this to run for non-spatial components
      # So must depend on spatial_ids
      req(input$ready, spatial_ids, questions_init())

      spatial_ready(TRUE)
      ui_questions_update(
        questions_init(),
        spatial_ids = spatial_ids
      )
    })

    # IDEA: Save values temporarily, so not lost if don't "Save Responses"?
    #   Modal warns user when switching deployments/models/species if have unsaved work.

    # Changes ------------------------
    # Reactive which holds currently answered questions
    # If the same as questions_init(), no change, else answered
    answers_changed <- reactive({
      req(questions_init(), input$ready, spatial_ready())
      q <- evals_list(questions_init())
      r <- sapply(names(q), \(qq) input[[qq]])

      chgs <- purrr::imap(q, \(qq, i) !identical_loose(qq, r[[i]]))

      chgs
    })

    observe({
      req(answers_changed())
      # Mark tab name as unsaved
      u <- unsaved()
      # Get parent session     # TODO: Is this fragile?
      id <- stringr::str_extract(session$ns(""), "^[^-]+")
      u[id] <- any(unlist(answers_changed()))
      unsaved(u)

      # Mark answers as changed and unsaved
      purrr::imap(answers_changed(), \(r, i) {
        shinyjs::toggleClass(
          paste0(i, "-label"),
          class = "answer-changed",
          condition = r
        )
      })
    }) |>
      bindEvent(answers_changed(), ignoreInit = TRUE)

    # Date last modified ---------------------------
    output$modified <- renderUI({
      req(!is.na(questions_init()$last_modified))
      tagList(
        em("Last modified"),
        br(),
        HTML(unique(questions_init()$last_modified))
      )
    })

    # Show Spatial IDs -----------------------------
    show_spatial_ids <- reactive({
      show_spatial(show_clicked(), questions_init(), input)
    })

    show_btn_ids <- reactive({
      dplyr::filter(questions_init(), .data$type == "spatial") |>
        dplyr::pull(.data$question_id) |>
        paste0("-show")
    })

    show_clicked_observe <- reactiveVal() # Store observers to create/destroy

    # If show button clicked, mark the last to happen in `show_clicked()`
    # These observes are created/destroyed when Evaluation questions change
    observe({
      # Destroy old
      purrr::walk(show_clicked_observe(), \(o) o$destroy())

      # Create new
      new_obs <- purrr::map(show_btn_ids(), \(i) {
        observe(show_clicked(rlang::set_names(i, input[[i]]))) |>
          bindEvent(input[[i]])
      })

      show_clicked_observe(new_obs)
    }) |>
      bindEvent(questions_init()) # Only react if we have a new set of questions

    # Save evaluations ----------------------------------------------

    observe({
      # IDEA: Warn user if overwriting?
      save_evaluations(
        questions = questions_init(),
        reactiveValuesToList(input),
        user_id = opts$user_id()
      )
      saved(saved() + 1)
    }) |>
      bindEvent(input$save)

    # Save/reset buttons -------------------------------------------

    observe({
      req(answers_changed())

      chg <- any(unlist(answers_changed()))

      if (!chg) {
        updateActionButton(
          inputId = "save",
          label = "No Changes to Save",
          disabled = TRUE
        )
        updateActionButton(
          inputId = "reset",
          label = "No Changes to Reset",
          disabled = TRUE
        )
      } else {
        updateActionButton(
          inputId = "save",
          label = "Save Responses",
          disabled = FALSE
        )
        updateActionButton(
          inputId = "reset",
          label = "Reset Responses",
          disabled = FALSE
        )
      }
      shinyjs::toggleClass("save", class = "btn-success", condition = chg)
      shinyjs::toggleClass("reset", class = "btn-warning", condition = chg)
    })

    # Return --------------------------------------------------------
    list(
      "show_spatial_ids" = show_spatial_ids,
      "show_clicked" = show_clicked
    )
  })
}


#' Get a list of selected spatial areas
#'
#' Returns a list of selected spatial areas by question value. Used to
#' show selections on the map when "Show identified area" button associated
#' with spatial questions is clicked.
#'
#' @param show_clicked Button input for "Show identified area" for
#'   a specific spatial question. Only contains buttons just clicked.
#' @param questions Data frame of original questions.
#' @param input Input.
#'
#' @returns Named list of Question values and spatial subunits for each.
#'
#' @export
#' @examples
#' # Example from test_page_summary()
#' c <- "deployment_subunits"
#' d <- "deployment1"
#' m <- "bam_v5_can71"
#' s <- "BBWO"
#' o <- 2
#' v <- "Confident"
#' sp <- paste(d, m, s, c, o, 0, sep = "_")
#'
#' input <- list(c(4,5,9))
#' names(input) <- paste0(sp, "-", v)
#' clicked <- paste0(sp, "-show")
#' questions <- test_questions(c, d, m, s)
#' show_spatial(clicked, questions, input)
#'
#' # Example from test_page_preditions()
#' c <- "spatial_prediction"
#' d <- "deployment1"
#' m <- "bam_v5_can71"
#' s <- "BBWO"
#' o <- 1
#' v <- c("Severe_over", "Moderate_over", "Accurate", "Moderate_under", "Severe_under", "Unknown")
#' sp <- paste(d, m, s, c, o, 0, sep = "_")
#'
#' input <- list(c(4,5,9), NULL, NULL, c(3,5,10), NULL, NULL)
#' names(input) <- paste0(sp, "-", v)
#' clicked <- paste0(sp, "-show")
#' questions <- test_questions(c, d, m, s)
#' show_spatial(clicked, questions, input)

show_spatial <- function(show_clicked, questions, input) {
  req(show_clicked)

  nms <- questions |>
    dplyr::filter(
      .data$question_id == stringr::str_remove(show_clicked, "-show")
    ) |>
    dplyr::mutate(
      id_spatial = purrr::map2(.data$question_id, .data$values, \(i, v) {
        paste0(i, "-", value_to_input(unlist(v)))
      })
    ) |>
    dplyr::pull(.data$id_spatial) |>
    unlist()

  spatial_ids <- purrr::map(nms, \(x) input[[x]])

  nms <- nms |>
    stringr::str_extract("[^-]*$") |>
    fmt_pretty()

  rlang::set_names(spatial_ids, nms)
}
