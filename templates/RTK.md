# RTK - Rust Token Killer

**Usage**: Token-optimized CLI proxy (60-90% savings on dev operations)

## Meta Commands (always use rtk directly)

```bash
rtk gain              # Show token savings analytics
rtk gain --history    # Show command usage history with savings
rtk discover          # Analyze agent history for missed opportunities
rtk proxy <cmd>       # Execute raw command without filtering (for debugging)
```

## Installation Verification

```bash
rtk --version         # Should show: rtk X.Y.Z
rtk gain              # Should work (not "command not found")
which rtk             # Verify correct binary
```

⚠️ **Name collision**: If `rtk gain` fails, you may have reachingforthejack/rtk (Rust Type Kit) installed instead.

## Hook-Based Usage

When installed, common commands are automatically rewritten by the agent hook
(Claude Code: `rtk hook claude` in PreToolUse/Bash).
Example: `git status` → `rtk git status` (transparent, 0 tokens overhead).

Full background: [ref/20-tokens.md](~/.config/ai-standards/ref/20-tokens.md) in ai-standards.
