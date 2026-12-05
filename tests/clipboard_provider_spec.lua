-- Run from the checkout:
-- nvim --headless -u init.lua -c "lua dofile('tests/clipboard_provider_spec.lua')"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local clipboard = require("config.clipboard")

local tmp_dir = vim.fn.tempname()
vim.fn.mkdir(tmp_dir, "p")

local servers = {}
local function make_live_socket(path)
  local server = vim.uv.new_pipe(false)
  assert(server:bind(path), "failed to bind live socket: " .. path)
  assert(server:listen(16, function() end), "failed to listen on socket: " .. path)
  servers[#servers + 1] = server
  return server
end

local function make_stale_socket(path)
  local out = vim.fn.system({
    "python3",
    "-c",
    "import socket, sys; s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.close()",
    path,
  })
  assert(vim.v.shell_error == 0, "failed to create stale socket: " .. out)
  local stat = vim.uv.fs_stat(path)
  assert(stat and stat.type == "socket", "stale socket file must remain on disk")
end

local function all_executables(map)
  return function(name)
    return map[name] and 1 or 0
  end
end

local ok, err = xpcall(function()
  -- 1. Live vs stale Unix domain socket probing
  local live_1 = tmp_dir .. "/wayland-1"
  local stale_2 = tmp_dir .. "/wayland-2"
  make_live_socket(live_1)
  make_stale_socket(stale_2)

  assert(clipboard.is_wayland_socket_live(live_1) == true, "live socket must probe true")
  assert(clipboard.is_wayland_socket_live(stale_2) == false, "stale socket must probe false (ECONNREFUSED)")
  assert(clipboard.is_wayland_socket_live(tmp_dir .. "/wayland-99") == false, "missing socket must probe false")

  -- 2. Stale WAYLAND_DISPLAY in local session is repaired to the live socket,
  --    skipping a higher-numbered stale socket (wayland-2 stale, wayland-1 live).
  local env = {
    XDG_RUNTIME_DIR = tmp_dir,
    WAYLAND_DISPLAY = "wayland-2",
  }
  local resolved = clipboard.resolve_wayland_display({ env = env })
  assert(resolved == "wayland-1", "expected live wayland-1, got " .. tostring(resolved))
  assert(env.WAYLAND_DISPLAY == "wayland-1", "WAYLAND_DISPLAY must update to live socket")

  -- 3. Numeric sort picks wayland-10 over wayland-1 (not lexicographical order).
  local live_10 = tmp_dir .. "/wayland-10"
  make_live_socket(live_10)
  local env_num = { XDG_RUNTIME_DIR = tmp_dir }
  local resolved_num = clipboard.resolve_wayland_display({ env = env_num })
  assert(resolved_num == "wayland-10", "expected wayland-10 over wayland-1, got " .. tostring(resolved_num))

  -- 4. When only stale sockets exist, resolve_wayland_display clears WAYLAND_DISPLAY and returns nil.
  local stale_dir = tmp_dir .. "/only-stale"
  vim.fn.mkdir(stale_dir, "p")
  make_stale_socket(stale_dir .. "/wayland-1")
  local env_stale = {
    XDG_RUNTIME_DIR = stale_dir,
    WAYLAND_DISPLAY = "wayland-1",
  }
  assert(clipboard.resolve_wayland_display({ env = env_stale }) == nil, "only-stale dir must return nil")
  assert(env_stale.WAYLAND_DISPLAY == nil, "stale WAYLAND_DISPLAY must be cleared")

  local provider_stale = clipboard.select_provider({
    env = { XDG_RUNTIME_DIR = stale_dir, WAYLAND_DISPLAY = "wayland-1" },
    executable = all_executables({ ["wl-copy"] = true, ["wl-paste"] = true }),
    has_mac = false,
  })
  assert(provider_stale == "osc52", "stale wayland socket must fall back to osc52, got " .. provider_stale)

  -- 5. Over SSH, never pick wl-copy/xclip/pbcopy even when a live Wayland socket exists.
  for _, ssh_var in ipairs({ "SSH_CONNECTION", "SSH_CLIENT", "SSH_TTY" }) do
    local ssh_env = {
      XDG_RUNTIME_DIR = tmp_dir,
      WAYLAND_DISPLAY = "wayland-1",
      DISPLAY = ":0",
      [ssh_var] = "remote",
    }
    assert(clipboard.is_ssh(ssh_env) == true, ssh_var .. " must be detected as SSH")
    assert(clipboard.resolve_wayland_display({ env = ssh_env }) == nil, "SSH must not resolve local Wayland")
    local provider_ssh = clipboard.select_provider({
      env = ssh_env,
      executable = all_executables({ ["wl-copy"] = true, ["wl-paste"] = true, xclip = true, pbcopy = true }),
      has_mac = true,
    })
    assert(provider_ssh == "osc52", ssh_var .. " without tmux must select osc52, got " .. provider_ssh)

    ssh_env.TMUX = "/tmp/tmux-1000/default,123,0"
    local provider_ssh_tmux = clipboard.select_provider({
      env = ssh_env,
      executable = all_executables({ ["wl-copy"] = true, ["wl-paste"] = true, tmux = true }),
      has_mac = false,
    })
    assert(provider_ssh_tmux == "tmux", ssh_var .. " with tmux must select tmux, got " .. provider_ssh_tmux)
  end

  -- 6. Local Wayland session with live socket selects wl-copy.
  local provider_local = clipboard.select_provider({
    env = { XDG_RUNTIME_DIR = tmp_dir },
    executable = all_executables({ ["wl-copy"] = true, ["wl-paste"] = true }),
    has_mac = false,
  })
  assert(provider_local == "wl-copy", "local live Wayland must select wl-copy, got " .. provider_local)

  -- 7. Absolute WAYLAND_DISPLAY path is supported, and missing XDG_RUNTIME_DIR is populated
  --    when falling back to /run/user/<uid>.
  local env_abs = { XDG_RUNTIME_DIR = stale_dir, WAYLAND_DISPLAY = live_1 }
  assert(clipboard.resolve_wayland_display({ env = env_abs }) == live_1, "absolute WAYLAND_DISPLAY must resolve")

  local env_no_xdg = { WAYLAND_DISPLAY = "wayland-1" }
  local resolved_no_xdg = clipboard.resolve_wayland_display({
    env = env_no_xdg,
    uid = 4242,
    probe = function(path)
      return path == "/run/user/4242/wayland-1"
    end,
  })
  assert(resolved_no_xdg == "wayland-1", "fallback uid path must resolve")
  assert(env_no_xdg.XDG_RUNTIME_DIR == "/run/user/4242", "missing XDG_RUNTIME_DIR must be set for wl-copy")

  -- 8. End-to-end startup under simulated SSH + stale wayland-1 socket.
  local probe_out = vim.fn.system({
    "env",
    "-u", "TMUX",
    "SSH_CONNECTION=ssh-client",
    "XDG_RUNTIME_DIR=" .. stale_dir,
    "WAYLAND_DISPLAY=wayland-1",
    "nvim", "--headless", "-u", root .. "/init.lua",
    "-c", "lua io.write(tostring(vim.g.clipboard) .. '|' .. tostring(vim.fn['provider#clipboard#Executable']()))",
    "-c", "qa!",
  })
  assert(vim.v.shell_error == 0, "headless SSH startup failed: " .. probe_out)
  assert(probe_out == "osc52|OSC 52", "expected osc52|OSC 52 under SSH, got: " .. probe_out)
end, debug.traceback)

for _, server in ipairs(servers) do
  if not server:is_closing() then
    server:close()
  end
end
vim.fn.delete(tmp_dir, "rf")

if not ok then
  io.stderr:write(err .. "\n")
  vim.cmd("cq!")
end

print("clipboard_provider_spec: OK")
vim.cmd("qa!")
