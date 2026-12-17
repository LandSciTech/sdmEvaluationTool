#' Fetch and format submitted evaluations
#'
#' @param user_ids Character. User ID(s).
#' @param deployment_id Character. Deployment ID
#'
#' @returns Data frame of evaluation details
#'
#' @export
#' @examplesIf have_data()
#' prep_evaluations("testuser") # Returns 0 rows if no evaluations

prep_evaluations <- function(user_ids, deployment_id = NULL) {
  con <- withr::local_db_connection(db_connect_check())

  db_read_evaluations(
    con,
    deployment_id = deployment_id,
    user_id = user_ids
  ) |>
    dplyr::mutate(
      answers = purrr::map(.data$evaluation_body, evals_extract),
      abandoned = purrr::map_lgl(.data$answers, \(a) any(a$abandoned)),
      answers = purrr::pmap(
        list(.data$deployment_id, .data$material_id, .data$answers),
        \(d, m, a) {
          # If necessary, add order and part
          if ("order" %in% names(a)) {
            a <- dplyr::mutate(
              a,
              question_id = paste(d, m, .data$order, .data$part, sep = "_")
            )
          }
          # Either way, get rid of abandoned column
          dplyr::select(a, -"abandoned")
        }
      ),
      evals = purrr::map(.data$answers, evals_answered),
      last_modified = pmax(
        .data$evaluation_create_time,
        .data$evaluation_modify_time,
        na.rm = TRUE
      ) |>
        timestamp_from() |>
        fmt_time()
    ) |>
    dplyr::select(
      "deployment_id",
      "material_id",
      "last_modified",
      "abandoned",
      "evaluation_create_user",
      "evaluation_create_time",
      "evaluation_body",
      "answers",
      "evals"
    ) |>
    tidyr::unnest("evals")
}


#' Save evaluations
#'
#' @param questions Data frame. Data frame of questions; output of
#'   `prep_questions()`.
#' @param input_list List. List of Shiny inputs; output of
#'   `reactiveValuesToList(input)`
#' @param user_id Character. User ID.
#'
#' @export
#' @examplesIf have_data()
#' q <- prep_questions(
#'   "observations",
#'   "deployment_test",
#'   "bam_v5_can71",
#'   "BBWO",
#'   "testuser"
#' )
#' a <- test_input_evals(q) # Create example evaluations
#' save_evaluations(q, a, user_id = "testuser")
#'
#' # Compare
#' # Fetch saved from database
#' q <- prep_questions(
#'   "observations",
#'   "deployment_test",
#'   "bam_v5_can71",
#'   "BBWO",
#'   "testuser"
#' )
#' q <- evals_list(q) # Convert to list to compare
#' waldo::compare(a, q)

save_evaluations <- function(questions, input_list, user_id) {
  con <- withr::local_db_connection(db_connect_check())

  evals <- questions |>
    dplyr::rename("component_id" = "component") |>
    dplyr::mutate(
      deployment_material_id = stringr::str_remove(
        .data$question_id,
        "_\\d+_\\d+$"
      ),
      deployment_id = stringr::str_extract(
        .data$question_id,
        paste0("^.+(?=_", .data$material_id, ")")
      )
    ) |>
    dplyr::summarize(
      evaluation_body = response_to_json(
        .data$component_id,
        .env$questions,
        .env$input_list
      ),
      .by = c(
        "component_id",
        "material_id",
        "deployment_material_id",
        "deployment_id",
        "evaluation_create_user",
        "evaluation_create_time"
      )
    ) |>
    dplyr::mutate(
      # WAITING: Get correct usecases and Notes
      use_case = "Forestry",
      note_create_user = NA_character_,
      note_create_time = NA_integer_,
      note_body = NA_character_
    )

  if (all(is.na(questions$evaluation_create_user))) {
    # First response
    evals <- dplyr::mutate(
      evals,
      evaluation_create_user = .env$user_id,
      evaluation_create_time = timestamp_to(Sys.time()),
      evaluation_modify_user = NA_character_,
      evaluation_modify_time = NA_integer_
    )
  } else {
    # Modified response
    evals <- dplyr::mutate(
      evals,
      evaluation_create_time = timestamp_to(.data$evaluation_create_time),
      evaluation_modify_user = .env$user_id,
      evaluation_modify_time = timestamp_to(Sys.time())
    )
  }

  # Save to file
  dplyr::group_split(evals, .data$component_id) |>
    purrr::walk(\(e) {
      db_write_table(
        con,
        table = "evaluations",
        data = e,
        mode = "upsert"
      )
    })
}

#' Create JSON evaluation body
#'
#' Takes component, questions data frame, and input list from Shiny app and
#' converts responses (evaluations) to JSON body for saving to the data base.
#'
#' @param component_id Character. Component ID.
#' @param questions Data frame. From [prep_questions()].
#' @param input_list List of evaluation inputs.
#'
#' @export
#' @examples
#' q1 <- test_questions("model_fit", "deployment2", "bam_v5_can71", "BBWO")
#' q2 <- test_questions("model_summary", "deployment2", "bam_v5_can71", "BBWO")
#' i1 <- test_input_evals(q1)
#' i2 <- test_input_evals(q2)
#' response_to_json("model_fit", rbind(q1, q2), append(i1, i2))

response_to_json <- function(component_id, questions, input_list) {
  # - All responses have 'values' directly from the question
  # - Only spatial response have a list response including 'value' and 'subunit'

  # Examples:
  # Spatial - "values":["Sever over", ...], "response":[{"value":"Sever over", "subunits": [...]}]
  # Ordinal - "values":["Extremely","Very",...],"response":"Not at all"
  # Simple Text - "values":[],"response":"blahblah"

  # Ensure filtered to component_ids and non-button inputs
  input_list <- input_list[!stringr::str_detect(names(input_list), "-show$")]
  questions <- dplyr::filter(
    questions,
    .data$component %in% unique(.env$component_id)
  )

  evaluation_body <- questions |>
    dplyr::mutate(
      response = purrr::map2(
        .data$type,
        .data$question_id,
        \(type, question_id) {
          inputs <- input_list[stringr::str_detect(
            names(input_list),
            question_id
          )]
          if (!type %in% c("spatial", "ordinal")) {
            r <- unlist(inputs, use.names = FALSE)
          } else {
            r <- purrr::imap(inputs, \(v, i) {
              list(
                value = input_to_value(stringr::str_extract(i, "[A-Za-z_ ]+$")),
                subunits = v
              )
            }) |>
              unname()
          }
        }
      )
    ) |>
    dplyr::select("question_id", "label", "values", "response")

  jsonlite::toJSON(evaluation_body, auto_unbox = TRUE)
}

#' Get Evaluation Details for table display
#'
#' Retrieves evaluation details for a specific user based on their
#' role. For modelers, shows all evaluations across users for their deployments.
#' For evaluators, shows only their own evaluations. Returns a data frame with
#' deployment, model, species, component, and completion information.
#'
#' Assumes that the user has the assigned role for this deployment (checked earlier).
#'
#' This is used by the 'overview'/'summary'/'index' page.
#'
#' @param user_id Character string. User identifier
#' @param user_role Character string. User role ("modeler" or "evaluator")
#' @param deployment_id Character string. Deployment ID
#'
#' @returns Data frame with columns:
#'   - `evaluation_create_user_name`
#'   - `model_name`
#'   - `species_display`
#'   - `component_name`
#'   - `completed`
#'   - `started`
#'   - `n_q_display`
#'   - `n_q`
#'   - `n_q_complete`
#'
#' @export
#' @examplesIf have_data()
#' evals_table_prep("testuser", "evaluator", "deployment1")
#' evals_table_prep("testuser", "modeler", "deployment2")

evals_table_prep <- function(user_id, user_role, deployment_id) {
  con <- withr::local_db_connection(db_connect_check())
  validate(need(
    user_role %in% c("modeler", "evaluator"),
    "Overview table only relevant for modelers and evaluators"
  ))

  # Deployment we're working with
  access <- stringr::str_detect(
    user_role,
    db_read_user_info(con, user_id, deployment_id)$user_roles
  )

  if (!access) {
    message(
      "No access to '",
      deployment_id,
      "' for '",
      user_id,
      "' in the role of '",
      user_role,
      "'"
    )
    return(data.frame())
  }

  if (user_role == "modeler") {
    # If deployer/modeller, look at evaluators of this deployment
    deploy_user <- user_id
    eval_users <- dplyr::tbl(con, "access") |>
      dplyr::filter(.data$deployment_id == .env$deployment_id) |>
      dplyr::collect() |>
      dplyr::filter(stringr::str_detect(.data$user_roles, "evaluator")) |>
      dplyr::pull(.data$user_id)
    if (length(eval_users) == 0) return(data.frame())
  } else if (user_role == "evaluator") {
    # If user, looking at personal evaluations, deployer/modeller doesn't matter
    deploy_user <- NULL
    eval_users <- user_id
  }

  # Evaluation specifics
  evals <- evals_details(deployment_id, eval_users)

  if (nrow(evals) == 0) {
    return(data.frame())
  }

  # Evaluation formatting
  evals <- evals_formatted(evals)

  evals
}

#' Collect evaluation details
#'
#' Fetches expected evaluations from the deployment materials and matches to
#' answered evaluations in the database. Marks those specified as abandoned.
#' Used to create the overview table (`evals_table_prep()`) as well as to run
#' the logic behind the Abandoned button in the app.
#'
#' @param deployment_id Character. Deployment ID
#' @param eval_users Character. User ID(s) to fetch evaluations for.
#'
#' @returns Data frame of expected and answered questions
#'
#' @noRd
#' @examplesIf have_data()
#' evals_details("deployment1", "testuser")

evals_details <- function(deployment_id, eval_users) {
  # Expected evaluations for each user
  eval_expect <- evals_expected(deployment_id, eval_users)

  # Actual evaluations for each user
  eval_complete <- evals_completed(eval_expect, eval_users)

  # Collect evaluation details
  e <- dplyr::full_join(
    eval_expect,
    eval_complete,
    by = c(
      "evaluation_create_user",
      "deployment_id",
      "material_id"
    ),
    suffix = c("", ".eval")
  ) |>
    # Fill in missing where evalutions incomplete
    dplyr::mutate(
      n_q_complete = tidyr::replace_na(.data$n_q_complete, 0),
      # For totals, use recorded evaluations if available
      n_q = dplyr::if_else(!is.na(.data$n_q.eval), .data$n_q.eval, .data$n_q)
    )

  # Check if abandoned
  e <- e |>
    dplyr::mutate(
      abandoned = any(.data$abandoned, na.rm = TRUE),
      .by = c("deployment_id", "model_id", "species_id")
    )

  # Ensure the expected number of questions matches completed (if present)
  check_q_mismatch(e$n_q, e$n_q.eval)

  # Clean up
  e <- e |>
    dplyr::select(-"n_q.eval") |>
    dplyr::filter(.data$component_id != "app")

  e
}

evals_expected <- function(deployment_id, user_ids) {
  con <- withr::local_db_connection(db_connect_check())

  e <- db_read_deployment_materials(
    con,
    deployment_id = deployment_id
  ) |>
    dplyr::select(
      "deployment_id",
      "material_id",
      "model_id",
      "species_id",
      dplyr::contains("name"),
      "component_id"
    ) |>
    dplyr::mutate(species_id = tidyr::replace_na(.data$species_id, "ALL"))

  # Skip if no deployment materials
  if (nrow(e) == 0) {
    return(data.frame())
  }

  # Add 'app' level components and model-level 'app' materials
  # Required to get abandoned and to match completed

  e <- evals_app(e)

  # Add questions numbers expected
  q <- e |>
    dplyr::select("deployment_id", "component_id") |>
    dplyr::distinct() |>
    dplyr::mutate(
      n_q = purrr::map2_int(
        .data$deployment_id,
        .data$component_id,
        \(d, c) fetch_questions(d, c) |> nrow()
      )
    )

  e <- dplyr::full_join(e, q, by = c("deployment_id", "component_id"))

  # Expect these evaluations for each user
  e <- tidyr::expand_grid(e, evaluation_create_user = user_ids)

  e
}

evals_completed <- function(eval_expect, eval_users) {
  e <- prep_evaluations(eval_users)

  # If no evaluations, create placeholders
  if (nrow(e) == 0) {
    e <- eval_expect |>
      dplyr::select(
        "deployment_id",
        "material_id",
        "evaluation_create_user"
      ) |>
      dplyr::mutate(abandoned = FALSE, n_q = NA, n_q_complete = 0)
  }

  e
}

evals_formatted <- function(eval_details) {
  # Users details
  con <- withr::local_db_connection(db_connect_check())
  u <- unique(eval_details$evaluation_create_user)
  user <- dplyr::tbl(con, "users") |>
    dplyr::filter(.data$user_id %in% .env$u) |>
    dplyr::select(
      "evaluation_create_user" = "user_id",
      "evaluation_create_user_name" = "user_name"
    ) |>
    dplyr::collect()

  e <- eval_details |>
    dplyr::mutate(
      started = any(.data$n_q_complete > 0, na.rm = TRUE),
      completed = .data$n_q_complete == .data$n_q,
      completed = tidyr::replace_na(.data$completed, FALSE),
      n_q_display = paste0(.data$n_q_complete, "/", .data$n_q),
      # Icon for check mark?

      n_q_display = dplyr::if_else(
        .data$completed,
        paste0("\u00A0\u00A0", .data$n_q_display, " \u2714"),
        paste0(.data$n_q_display, "\u00A0\u00A0")
      ),
      .by = c("deployment_id", "model_id", "species_id", "component_id")
    ) |>
    dplyr::left_join(user, by = "evaluation_create_user") |>
    fmt_species() |>
    dplyr::mutate(
      component_name = fmt_pretty(.data$component_id),
      # To sort "Model" to the top, add space
      species_display = stringr::str_replace(
        .data$species_display,
        "^Model$",
        " Model Overall"
      )
    ) |>
    dplyr::mutate(
      model_abandoned = unique(.data$abandoned[.data$species_id == "ALL"]),
      .by = "model_name"
    ) |>
    dplyr::arrange(
      .data$model_name,
      .data$evaluation_create_user_name,
      .data$species_display
    ) |>
    # fmt:skip
    dplyr::select(
      #"deployment_id", #"deployment_description", "deployment_create_user", #"use_cases", 
      # , "species_id",
      #"evaluation_create_time", "evaluation_modify_user", "evaluation_modify_time",
      "abandoned", "model_abandoned",
      "evaluation_create_user_name",
      "model_name", "species_display", "component_name", 
      "completed", "started", 
      "n_q_display", dplyr::starts_with("n_q"),     

      # Keep IDs for filling in app inputs later
      "deployment_id", "model_id", "species_id"      
    ) |>
    dplyr::arrange(
      .data$model_name,
      .data$evaluation_create_user_name,
      .data$species_display,
      .data$component_name
    )

  e
}

#' Extract evaluations from JSON
#'
#' Parses JSON-formatted evaluation body into a data frame. Opposite of
#' [response_to_json()].
#'
#' @param json Character. JSON-formatted evaluation data
#'
#' @returns Data frame with evaluation information
#' @export
#'
#' @examples
#' evals_extract(test_evaluation_body())

evals_extract <- function(json) {
  json <- stringr::str_replace_all(json, "value\\b", "values")
  jsonlite::fromJSON(json) |>
    dplyr::mutate(
      abandoned = purrr::map2_lgl(.data$question_id, .data$response, \(q, r) {
        stringr::str_detect(q, "app_1_0") &&
          unlist(r) %in% c("yes", "Yes", TRUE)
      }),
      values = purrr::map(.data$values, listify),
      response = purrr::map(.data$response, listify)
    )
}

evals_app <- function(x) {
  app <- x |>
    dplyr::mutate(
      component_id = "app",
      material_id = glue::glue("{model_id}_{species_id}_{component_id}")
    ) |>
    dplyr::distinct()

  dplyr::bind_rows(x, app)
}


#' Convert to list
#'
#' Helper function to optionally convert to list. Useful for dealing with JSON
#' values extracted which may or may not already be in a list form. This function
#' converts to list, but avoids double nesting lists.
#'
#' @noRd
listify <- function(x) {
  if (!is.list(x)) {
    x <- list(x)
  }
  x
}

#' Calculate number of answered questions
#'
#' Summarizes evaluation data to count total questions and completed questions.
#'
#' This is used by the 'overview'/'summary'/'index' page.
#'
#' @param eval Data frame. Evaluation data with response column
#'
#' @returns Data frame with columns: n_q (total questions), n_q_complete
#' (completed questions)
#'
#' @export
#'
#' @examples
#' eval_data <- evals_extract(test_evaluation_body())
#' evals_answered(eval_data)
#'
#' eval_data <- evals_extract(test_evaluation_body(component_id = "model_fit_a"))
#' evals_answered(eval_data)
#'
#' eval_data <- evals_extract(test_evaluation_body(component_id = "model_fit_b"))
#' evals_answered(eval_data)

evals_answered <- function(eval) {
  eval |>
    dplyr::mutate(
      order = stringr::str_extract(.data$question_id, "\\d+(?=_\\d{1,2}$)"),
      part = stringr::str_extract(.data$question_id, "\\d+$")
    ) |>
    dplyr::mutate(
      count = purrr::map_lgl(.data$response, \(x) {
        any(unlist(x) %in% affirmative())
      }),
      count = any(.data$count),
      .by = c("order")
    ) |>
    dplyr::mutate(count = .data$count | .data$part == 0) |>
    dplyr::summarize(
      n_q = sum(.data$count),
      n_q_complete = sum(
        purrr::map_lgl(.data$response[.data$count], \(x) {
          # Only NULL, NA, "" should be considered missing; Also catch dataframes
          !is.null(x) &&
            ((is.data.frame(x) && any(x$subunits != "")) ||
              (!is.data.frame(x) && !is.na(x) && x != ""))
        })
      )
    )
}


#' Compare number of questions
#'
#' Compares the number of questions from those evaluated (`q2`) to those
#' calculated from the question data (`q1`). Questions from evaluated (`q2`) may
#' be `NA` if evaluations haven't been finished. Will error if values don't
#' match (ignoring `NA`s).
#'
#' @param q1 Vector of Integers. Number of questions calculated from Question
#' data (total questions available).
#' @param q2 Vector of Integers. Number of questions evaluated.
#'
#' @returns invisible or error if there is a mismatch.
#'
#' @examples
#' check_q_mismatch(c(1, 1, 2, 10, 6), c(1, 1, 2, 10, 6))
#' check_q_mismatch(c(10, 7, 1), c(10, NA, NA))
#' # check_q_mismatch(c(10, 11, 1), c(10, 10, NA)) # Error
#' @export

check_q_mismatch <- function(q1, q2) {
  if (!all(is.na(q2)) && any(q1[!is.na(q2)] != q2[!is.na(q2)], na.rm = TRUE)) {
    stop("Mismatch between evaluated and deployed questions", call. = FALSE)
  }
}

#' Convert questions to input list structure
#'
#' For comparing questions to Shiny input answers, convert the questions to the
#' same input list structure as returned in the Shiny app.
#'
#' @param questions Data frame. Data frame of questions; output of
#' `prep_questions()`.
#'
#' @returns List which imitates a Shiny input object
#'
#' @export
#' @examplesIf have_data()
#' q <- prep_questions(
#'   "observations",
#'   "deployment1",
#'   "bam_v5_can71",
#'   "BBWA",
#'   "testuser"
#' )
#' evals_list(q)
#'
#' q <- prep_questions(
#'   "model_summary",
#'   "deployment1",
#'   "bam_v5_can71",
#'   "BBWA",
#'   "testuser"
#' )
#' evals_list(q)

evals_list <- function(questions) {
  q <- questions |>
    dplyr::mutate(
      values = dplyr::if_else(
        !.data$type %in% "spatial",
        list(""),
        .data$values
      ),
      response = purrr::map(.data$response, \(r) {
        r <- if ("subunits" %in% names(r)) r$subunits else r
        r <- if (all(is.null(r) | is.na(r))) "" else r
        listify(r)
      })
    ) |>
    tidyr::unnest(cols = c("values", "response")) |>
    dplyr::mutate(
      input_id = purrr::map2_chr(.data$values, .data$question_id, \(v, q) {
        if (v != "") paste0(q, "-", value_to_input(v)) else q
      }),
      response = purrr::map(.data$response, \(r) {
        if (length(r) == 0) NULL else r
      })
    )
  rlang::set_names(as.list(q$response), q$input_id)
}
