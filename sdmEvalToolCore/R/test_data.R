#' Create an in-memory testing database
#'
#' For use by sdmEvalToolUI tests. Creates the tables and adds two deployments
#' with test users. `testuser` has evaluator access to all deployments,
#' `testuser2` has access to `deployment1` only, `testmodeler` has modeler
#' access to all deployments, and evaluator access to `deployment2`
#'
#' @returns An open SQLite database connection. Disconnect with
#'   [db_disconnect()] when finished.
#'
#' @export
#' @examples
#' con <- test_db()
#' db_read_user_info(con, "testuser", "deployment1")
#' db_disconnect(con)

test_db <- function() {

  dbname <- "file:sdm_eval_tool_test?mode=memory&cache=shared"
  con <- sdmEvalToolCore::db_connect(dbname)
  attr(con, "test_dbname") <- dbname
  rs <- DBI::dbSendQuery(con, "PRAGMA foreign_keys = ON;")
  DBI::dbClearResult(rs)
  sdmEvalToolCore::db_create_tables(con)

  users <- data.frame(
    user_id = c("testuser", "testuser2", "testmodeler"),
    user_name = c("Test User", "Test User2", "Test Modeler"),
    user_email = c("a@bc.com", "d@ef.com", "x@yz.com"),
    user_affiliation = "Testing",
    admin = FALSE,
    password = c("pass1", "pass2", "pass3")
  )

  deployments <- data.frame(
    deployment_id = c("deployment1", "deployment2"),
    deployment_name = c("Deployment 1", "Deployment 2"),
    deployment_description = c("Test deployment 1", "Test deployment 2"),
    deployment_create_user = "testmodeler",
    deployment_create_time = sdmEvalToolCore::timestamp_to(
      sdmEvalToolCore::now()
    ),
    deployment_settings = "[]",
    deployment_status = "published"
  )

  species <- sdmEvalToolCore::default_species_table_canada() |>
    dplyr::filter(.data$species_id == "BBWO")

  components <- sdmEvalToolCore::components |>
    dplyr::transmute(
      component_id = .data$component,
      component_description = .data$description,
      component_mandatory = .data$mandatory
    )

  models <- data.frame(
    model_id = "bam_v5_can71",
    model_name = "BAM v5 Can 71",
    model_description = "Test model",
    model_status = "published"
  )

  materials <- rbind(
    sdmEvalToolCore::prepare_material_entry(
      "bam_v5_can71",
      "BBWO",
      "observations",
      "testmodeler"
    ),
    sdmEvalToolCore::prepare_material_entry(
      "bam_v5_can71",
      NA,
      "model_metadata",
      "testmodeler"
    )
  )

  deployment_mat <- data.frame(
    deployment_material_id = glue::glue("deployment1_{materials$material_id}"),
    deployment_id = "deployment1",
    material_id = materials$material_id
  )

  access <- dplyr::tribble(
    ~user_id      , ~deployment_id , ~user_roles        ,
    "testuser"    , "deployment1"  , "evaluator"        ,
    "testuser"    , "deployment2"  , "evaluator"        ,
    "testuser2"   , "deployment1"  , "evaluator"        ,
    "testmodeler" , "deployment1"  , "modeler"          ,
    "testmodeler" , "deployment2"  , "modeler,evalutor"
  )

  sdmEvalToolCore::db_write_table(con, "users", users)
  sdmEvalToolCore::db_write_table(con, "species", species)
  sdmEvalToolCore::db_write_table(con, "components", components)
  sdmEvalToolCore::db_write_table(con, "models", models)
  sdmEvalToolCore::db_write_table(con, "materials", materials)
  sdmEvalToolCore::db_write_table(con, "deployments", deployments)
  sdmEvalToolCore::db_write_table(con, "deployment_materials", deployment_mat)
  sdmEvalToolCore::db_write_table(con, "access", access)

  con
}
