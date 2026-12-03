locals {
  # tflint-ignore: terraform_unused_declarations
  tags = merge({
    # TODO: Add additional workspace tags here
  }, var.workspace_tags, var.workflow_tags)

  # Master list of BUs taken from the your-org/orchestration repo under data/business-units
  # Each business unit listed here has its own top-level <bu>/ directory containing its
  # YAML request files - there's no shared wrapper directory.
  business_units = yamldecode(file("${path.module}/business_units.yaml")).business_units

  # Look for YAML files under each business unit's own top-level directory and keep them
  # in separate maps to reduce blast radius and make it easier to apply changes to
  # specific business units.
  business_unit_yaml_maps = {
    for bu in local.business_units :
    bu => {
      for file in fileset("${path.module}/${bu}", "*.yaml") :
      trimsuffix(file, ".yaml") => yamldecode(file("${path.module}/${bu}/${file}"))
    }
  }
}
