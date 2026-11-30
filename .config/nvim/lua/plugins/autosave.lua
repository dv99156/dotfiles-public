return {
  {
    "okuuva/auto-save.nvim",
    cmd = "ASToggle", -- Optional for lazy loading on command
    event = { "InsertLeave", "TextChanged" }, -- Trigger auto-save on leaving insert mode or changing text
    opts = {
      enabled = true, -- Start auto-save when the plugin is loaded
      trigger_events = {
        immediate_save = { "BufLeave", "FocusLost" }, -- Save immediately when switching buffers or losing window focus
        defer_save = { "InsertLeave", "TextChanged" }, -- Save after a delay when leaving insert mode or editing text
        cancel_deferred_save = { "InsertEnter" }, -- Cancel pending save if you start typing again
      },
      debounce_delay = 1000, -- Wait 1 second (1000ms) after typing stops before saving
    },
  },
}
