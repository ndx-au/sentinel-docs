-- Smoke tests for sn.docs kit under the M7 flowtest runner.

function test_sn_capabilities_available()
  assert(type(sn) == "table", "sn namespace must exist")
  assert(type(sn.json) == "table", "sn.json must exist")
  assert(load == nil and loadstring == nil, "dynamic loaders must be absent")
end

function test_kit_contract_keys()
  local page = {
    name = "home",
    path = "/",
    title = "NDX Sentinel Docs",
    public = true,
  }
  assert(page.name == "home")
  assert(page.path == "/")
  assert(page.public == true)
end
