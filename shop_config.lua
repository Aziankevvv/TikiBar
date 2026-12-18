-- Replace every placeholder with the name shown by `peripherals`.
return {
  bank = 6829,
  atm = 'casino_1', -- Set to the ATM name configured on your bank.
  modem = 'left',  -- Rednet modem to the bank and leaderboard.
  adminMonitor = 'right', -- Admin monitor directly on the computer's right side.
  adminPassword = 'Filipp',
  speaker = 'speaker_1', -- Optional; sounds are skipped if absent.
  stocks = { 'stock_inventory' },
  -- Each output is the hopper or inventory for that particular side.
  sides = {
    { monitor='monitor_1', drive='drive_1', output='hopper_1' },
    { monitor='monitor_2', drive='drive_2', output='hopper_2' },
    { monitor='monitor_3', drive='drive_3', output='hopper_3' },
    { monitor='monitor_4', drive='drive_4', output='hopper_4' },
  },
  idleSeconds = 120,
  adminIdleSeconds = 120,
}
