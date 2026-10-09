-- Server/Tests/ListPackagesTests.lua
---@diagnostic disable: duplicate-set-field

local function CaptureOutput(fn)
    local lines = {}
    local original_log = Middleware.Diagnostics.Log
    local original_error = Middleware.Diagnostics.Error
    local original_warn = Middleware.Diagnostics.Warn
    Middleware.Diagnostics.Log = function(...) table.insert(lines, string.format(...)) end
    Middleware.Diagnostics.Error = function(...) table.insert(lines, "[error] " .. string.format(...)) end
    Middleware.Diagnostics.Warn = function(...) table.insert(lines, "[warn] " .. string.format(...)) end
    local ok, err = xpcall(fn, debug.traceback)
    Middleware.Diagnostics.Log = original_log
    Middleware.Diagnostics.Error = original_error
    Middleware.Diagnostics.Warn = original_warn
    return ok, err, lines
end

Collider.describe("Middleware.Diagnostics.FormatPackageList", function()
    Collider.it("formats empty loaded list", function()
        local lines = Middleware.Diagnostics.FormatPackageList({}, { is_all_mode = false })
        Collider.expect(#lines).to.equal(2)
        Collider.expect(lines[1]).to.equal("=== Loaded Packages (0) ===")
        Collider.expect(lines[2]).to.equal("  (No packages found)")
    end)

    Collider.it("formats empty installed list", function()
        local lines = Middleware.Diagnostics.FormatPackageList({}, { is_all_mode = true })
        Collider.expect(#lines).to.equal(2)
        Collider.expect(lines[1]).to.equal("=== Installed Packages (0) ===")
        Collider.expect(lines[2]).to.equal("  (No packages found)")
    end)

    Collider.it("maps all 5 known package types and unknown type", function()
        local pkgs = {
            { name = "pkg_script", type = 1, version = "1.0", author = "Auth", title = "Script Pkg" },
            { name = "pkg_gamemode", type = 2, version = "1.0", author = "Auth", title = "GM Pkg" },
            { name = "pkg_loading", type = 4, version = "1.0", author = "Auth", title = "Loading Pkg" },
            { name = "pkg_map", type = 16, version = "1.0", author = "Auth", title = "Map Pkg" },
            { name = "pkg_cmodule", type = 32, version = "1.0", author = "Auth", title = "CMod Pkg" },
            { name = "pkg_unknown", type = 99, version = "1.0", author = "Auth", title = "Unknown Pkg" },
        }
        local lines = Middleware.Diagnostics.FormatPackageList(pkgs, { is_all_mode = false })
        Collider.expect(#lines).to.equal(7)
        Collider.expect(lines[1]).to.equal("=== Loaded Packages (6) ===")
        Collider.expect(lines[2]).to.equal("  - [CModule] pkg_cmodule (v1.0) by Auth - CMod Pkg")
        Collider.expect(lines[3]).to.equal("  - [GameMode] pkg_gamemode (v1.0) by Auth - GM Pkg")
        Collider.expect(lines[4]).to.equal("  - [LoadingScreen] pkg_loading (v1.0) by Auth - Loading Pkg")
        Collider.expect(lines[5]).to.equal("  - [Map] pkg_map (v1.0) by Auth - Map Pkg")
        Collider.expect(lines[6]).to.equal("  - [Script] pkg_script (v1.0) by Auth - Script Pkg")
        Collider.expect(lines[7]).to.equal("  - [Unknown (99)] pkg_unknown (v1.0) by Auth - Unknown Pkg")
    end)

    Collider.it("omits title suffix when title equals name", function()
        local pkgs = {
            { name = "my-tool", type = 1, version = "0.1", author = "Dev", title = "my-tool" },
        }
        local lines = Middleware.Diagnostics.FormatPackageList(pkgs, { is_all_mode = false })
        Collider.expect(#lines).to.equal(2)
        Collider.expect(lines[2]).to.equal("  - [Script] my-tool (v0.1) by Dev")
    end)

    Collider.it("falls back to Unknown for nil or empty metadata", function()
        local pkgs = {
            { name = "sparse-pkg" },
        }
        local lines = Middleware.Diagnostics.FormatPackageList(pkgs, { is_all_mode = false })
        Collider.expect(#lines).to.equal(2)
        Collider.expect(lines[2]).to.equal("  - [Unknown (nil)] sparse-pkg (vUnknown) by Unknown - Unknown")
    end)

    Collider.it("formats installed packages with loaded and unloaded statuses", function()
        local pkgs = {
            { name = "pkg_a", type = 1, version = "1.0", author = "Dev", title = "Pkg A" },
            { name = "pkg_b", type = 1, version = "1.0", author = "Dev", title = "Pkg B" },
        }
        local loaded_map = {
            ["pkg_a"] = true,
            ["pkg_b"] = false,
        }
        local lines = Middleware.Diagnostics.FormatPackageList(pkgs, { is_all_mode = true, loaded_by_name = loaded_map })
        Collider.expect(#lines).to.equal(3)
        Collider.expect(lines[1]).to.equal("=== Installed Packages (2) ===")
        Collider.expect(lines[2]).to.equal("  - [Loaded] [Script] pkg_a (v1.0) by Dev - Pkg A")
        Collider.expect(lines[3]).to.equal("  - [Unloaded] [Script] pkg_b (v1.0) by Dev - Pkg B")
    end)

    Collider.it("sorts packages alphabetically without mutating the caller array", function()
        local p1 = { name = "zebra", type = 1, version = "1.0", author = "A", title = "Z" }
        local p2 = { name = "apple", type = 1, version = "1.0", author = "A", title = "A" }
        local input = { p1, p2 }
        local lines = Middleware.Diagnostics.FormatPackageList(input, { is_all_mode = false })
        Collider.expect(input[1]).to.equal(p1)
        Collider.expect(input[2]).to.equal(p2)
        Collider.expect(lines[2]:find("apple") ~= nil).to.equal(true)
        Collider.expect(lines[3]:find("zebra") ~= nil).to.equal(true)
    end)

    Collider.it("safely handles metadata containing percent signs", function()
        local pkgs = {
            { name = "pkg%s", type = 1, version = "%d.%d", author = "%s%%", title = "100% Works" },
        }
        local lines = Middleware.Diagnostics.FormatPackageList(pkgs, { is_all_mode = false })
        Collider.expect(#lines).to.equal(2)
        Collider.expect(lines[2]).to.equal("  - [Script] pkg%s (v%d.%d) by %s%% - 100% Works")
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleListPackages", function()
    Collider.it("defaults to loaded mode and queries only loaded packages", function()
        local query_calls = {}
        local providers = {
            get_packages = function(only_loaded)
                table.insert(query_calls, only_loaded)
                return {
                    { name = "alpha", type = 1, version = "1.0", author = "Voltaism", title = "Alpha" },
                }
            end,
            is_package_loaded = function()
                error("is_package_loaded should not be called in loaded mode")
            end,
        }

        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleListPackages(nil, nil, providers)
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#query_calls).to.equal(1)
        Collider.expect(query_calls[1]).to.equal(true)
        Collider.expect(lines[1]).to.equal("=== Loaded Packages (1) ===")
        Collider.expect(lines[2]).to.equal("  - [Script] alpha (v1.0) by Voltaism - Alpha")
    end)

    Collider.it("handles explicit 'loaded' mode", function()
        local query_calls = {}
        local providers = {
            get_packages = function(only_loaded)
                table.insert(query_calls, only_loaded)
                return {}
            end,
        }

        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleListPackages("loaded", nil, providers)
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#query_calls).to.equal(1)
        Collider.expect(query_calls[1]).to.equal(true)
        Collider.expect(lines[1]).to.equal("=== Loaded Packages (0) ===")
    end)

    Collider.it("handles 'all' and '--all' querying all packages and resolving status", function()
        for _, mode in ipairs({ "all", "--all" }) do
            local query_calls = {}
            local status_calls = {}
            local providers = {
                get_packages = function(only_loaded)
                    table.insert(query_calls, only_loaded)
                    return {
                        { name = "p_loaded", type = 1, version = "1.0", author = "A", title = "p_loaded" },
                        { name = "p_unloaded", type = 1, version = "1.0", author = "A", title = "p_unloaded" },
                    }
                end,
                is_package_loaded = function(name)
                    table.insert(status_calls, name)
                    return name == "p_loaded"
                end,
            }

            local ok, _, lines = CaptureOutput(function()
                Middleware.Diagnostics.HandleListPackages(mode, nil, providers)
            end)

            Collider.expect(ok).to.equal(true)
            Collider.expect(#query_calls).to.equal(1)
            Collider.expect(query_calls[1]).to.equal(false)
            Collider.expect(#status_calls).to.equal(2)
            Collider.expect(lines[1]).to.equal("=== Installed Packages (2) ===")
            Collider.expect(lines[2]).to.equal("  - [Loaded] [Script] p_loaded (v1.0) by A")
            Collider.expect(lines[3]).to.equal("  - [Unloaded] [Script] p_unloaded (v1.0) by A")
        end
    end)

    Collider.it("bypasses query when packages override is supplied", function()
        local query_calls = {}
        local providers = {
            get_packages = function(only_loaded)
                table.insert(query_calls, only_loaded)
                return {}
            end,
        }

        local injected = {
            { name = "mock_pkg", type = 2, version = "2.0", author = "Tester", title = "Mock GM" },
        }

        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleListPackages(nil, injected, providers)
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#query_calls).to.equal(0)
        Collider.expect(lines[1]).to.equal("=== Loaded Packages (1) ===")
        Collider.expect(lines[2]).to.equal("  - [GameMode] mock_pkg (v2.0) by Tester - Mock GM")
    end)

    Collider.it("reports error on invalid mode without querying", function()
        local query_calls = {}
        local providers = {
            get_packages = function(only_loaded)
                table.insert(query_calls, only_loaded)
                return {}
            end,
        }

        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleListPackages("invalid_flag", nil, providers)
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#query_calls).to.equal(0)
        Collider.expect(#lines).to.equal(1)
        Collider.expect(lines[1]).to.equal("[error] Usage: list_packages [loaded|all|--all]")
    end)

    Collider.it("reports error on extra console arguments without querying", function()
        local ok, _, lines = CaptureOutput(function()
            -- Simulated console call: list_packages all extra
            Middleware.Diagnostics.HandleListPackages("all", "extra")
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#lines).to.equal(1)
        Collider.expect(lines[1]).to.equal("[error] Usage: list_packages [loaded|all|--all]")
    end)
end)

Collider.describe("Middleware.Diagnostics.InitPackageTypeNames", function()
    Collider.it("warns when enum table is nil or empty", function()
        local ok, _, lines = CaptureOutput(function()
            local count = Middleware.Diagnostics.InitPackageTypeNames({})
            Collider.expect(count).to.equal(0)
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#lines).to.equal(1)
        Collider.expect(lines[1]:find("PackageType enum was not found or contains no valid types") ~= nil).to.equal(true)

        -- Formatting now falls back to Unknown
        local out = Middleware.Diagnostics.FormatPackageList({ { name = "sample", type = 1 } })
        Collider.expect(out[2]:find("%[Unknown %(1%)%]") ~= nil).to.equal(true)

        -- Restore global PackageType
        Middleware.Diagnostics.InitPackageTypeNames()
    end)

    Collider.it("populates dynamically from custom enum table and ignores negative/non-numeric values", function()
        local custom_enum = {
            SpecialType = 100,
            All = -1,
            InvalidStr = "foo",
        }

        local ok, _, lines = CaptureOutput(function()
            local count = Middleware.Diagnostics.InitPackageTypeNames(custom_enum)
            Collider.expect(count).to.equal(1)
        end)

        Collider.expect(ok).to.equal(true)
        Collider.expect(#lines).to.equal(0)

        local out = Middleware.Diagnostics.FormatPackageList({ { name = "custom_pkg", type = 100 } })
        Collider.expect(out[2]:find("%[SpecialType%]") ~= nil).to.equal(true)

        -- Restore global PackageType
        Middleware.Diagnostics.InitPackageTypeNames()
    end)
end)
