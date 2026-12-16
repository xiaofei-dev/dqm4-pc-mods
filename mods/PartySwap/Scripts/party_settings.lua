-- Keyboard virtual key, 0 disables it. F10 = 0x79, Home = 0x24.
-- XInput A (Cross) only. Short press confirms on release, long press swaps.
-- Set pad to 0 to keep native input timing. B always passes through.
return {key=0x79, pad=0x1000, hold_ms=1000}
