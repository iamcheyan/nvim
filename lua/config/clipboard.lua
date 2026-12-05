-- Cross-platform clipboard provider selection and Wayland socket probing.
local M = {}

local function non_empty(value)
  return type(value) == "string" and value ~= ""
end

---Return true when running inside an SSH session.
---@param env? table
---@return boolean
function M.is_ssh(env)
  env = env or vim.env
  return non_empty(env.SSH_CONNECTION)
    or non_empty(env.SSH_CLIENT)
    or non_empty(env.SSH_TTY)
end

---Verify that a Unix domain socket exists and has a listening server.
---A stale socket file left after a compositor exits still reports type="socket"
---to fs_stat() and only fails with ECONNREFUSED on connect().
---@param sock_path string
---@return boolean
function M.is_wayland_socket_live(sock_path)
  if not non_empty(sock_path) then
    return false
  end
  local stat = vim.uv.fs_stat(sock_path)
  if not stat or stat.type ~= "socket" then
    return false
  end
  local pipe = vim.uv.new_pipe(false)
  if not pipe then
    return false
  end
  local done = false
  local connected = false
  local ok = pcall(function()
    pipe:connect(sock_path, function(err)
      connected = (err == nil)
      done = true
      if not pipe:is_closing() then
        pipe:close()
      end
    end)
  end)
  if not ok then
    if not pipe:is_closing() then
      pipe:close()
    end
    return false
  end
  vim.wait(100, function()
    return done
  end, 1, true)
  if not pipe:is_closing() then
    pipe:close()
  end
  return connected
end

---Resolve a live Wayland display socket for local sessions, repairing stale
---WAYLAND_DISPLAY values (e.g. inside a long-lived local tmux session).
---Returns nil for SSH sessions so remote host sockets are never probed.
---@param opts? table
---@return string|nil
function M.resolve_wayland_display(opts)
  opts = opts or {}
  local env = opts.env or vim.env
  if not opts.allow_ssh and M.is_ssh(env) then
    return nil
  end

  local runtime_dir = env.XDG_RUNTIME_DIR
  if not non_empty(runtime_dir) then
    local uid = opts.uid
    if uid == nil then
      uid = (vim.uv.getuid and vim.uv.getuid()) or vim.fn.getuid()
    end
    runtime_dir = "/run/user/" .. tostring(uid)
  end

  local probe = opts.probe or M.is_wayland_socket_live

  local function socket_path(name)
    if name:sub(1, 1) == "/" then
      return name
    end
    return vim.fs.joinpath(runtime_dir, name)
  end

  -- 1. Keep current WAYLAND_DISPLAY when it points to a live socket.
  if non_empty(env.WAYLAND_DISPLAY) and probe(socket_path(env.WAYLAND_DISPLAY)) then
    if env.WAYLAND_DISPLAY:sub(1, 1) ~= "/" and not non_empty(env.XDG_RUNTIME_DIR) then
      env.XDG_RUNTIME_DIR = runtime_dir
    end
    return env.WAYLAND_DISPLAY
  end

  -- 2. Scan runtime_dir for live wayland-<N> sockets, preferring the highest number.
  local handle = vim.uv.fs_scandir(runtime_dir)
  if handle then
    local candidates = {}
    while true do
      local name = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      local num = name:match("^wayland%-(%d+)$")
      if num then
        candidates[#candidates + 1] = { name = name, num = tonumber(num) }
      end
    end
    table.sort(candidates, function(a, b)
      return a.num > b.num
    end)
    for _, candidate in ipairs(candidates) do
      if probe(socket_path(candidate.name)) then
        env.WAYLAND_DISPLAY = candidate.name
        if not non_empty(env.XDG_RUNTIME_DIR) then
          env.XDG_RUNTIME_DIR = runtime_dir
        end
        return candidate.name
      end
    end
  end

  -- No live socket exists; clear stale variable so child tools don't try a dead socket.
  if env.WAYLAND_DISPLAY ~= nil then
    env.WAYLAND_DISPLAY = nil
  end
  return nil
end

---Choose the Neovim 0.12 builtin clipboard provider name for the current session.
---Over SSH, always route through tmux or OSC 52 so copies reach the local client
---instead of attempting to connect to a remote desktop display.
---@param opts? table
---@return string
function M.select_provider(opts)
  opts = opts or {}
  local env = opts.env or vim.env
  local executable = opts.executable or vim.fn.executable
  local has_mac = opts.has_mac
  if has_mac == nil then
    has_mac = vim.fn.has("mac") == 1
  end

  if M.is_ssh(env) then
    if non_empty(env.TMUX) and executable("tmux") == 1 then
      return "tmux"
    end
    return "osc52"
  end

  local resolve_wayland = opts.resolve_wayland or M.resolve_wayland_display
  local wayland_display = resolve_wayland(opts)
  if wayland_display and executable("wl-copy") == 1 and executable("wl-paste") == 1 then
    return "wl-copy"
  elseif has_mac and executable("pbcopy") == 1 then
    return "pbcopy"
  elseif executable("win32yank.exe") == 1 then
    return "win32yank"
  elseif non_empty(env.DISPLAY) and executable("xclip") == 1 then
    return "xclip"
  elseif non_empty(env.TMUX) and executable("tmux") == 1 then
    return "tmux"
  else
    return "osc52"
  end
end

function M.setup()
  vim.opt.clipboard = ""
  vim.g.clipboard = M.select_provider()
end

return M
