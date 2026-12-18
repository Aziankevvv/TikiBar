-- Replace every placeholder with the name shown by `peripherals`.
return {
  bank = 6829,
  atm = 'casino_1', -- Set to the ATM name configured on your bank.
  modem = 'left',  -- Rednet modem to the bank and leaderboard.
  adminMonitor = 'right', -- Admin monitor directly on the computer's right side.
  adminPassword = 'Filipp',
  speakers = { 'speaker_108', 'speaker_109', 'speaker_110', 'speaker_111' }, -- Optional; all connected speakers play together.
  stocks = { 'binniecore:tile_machine_68' },
  -- Each output is the dropper belonging to that particular side.
  sides = {
    { monitor='monitor_260', drive='drive_99',  output='minecraft:dropper_6' },
    { monitor='monitor_261', drive='drive_100', output='minecraft:dropper_7' },
    { monitor='monitor_262', drive='drive_101', output='minecraft:dropper_8' },
    { monitor='monitor_259', drive='drive_98',  output='minecraft:dropper_5' },
  },
  idleSeconds = 120,
  adminIdleSeconds = 120,
}
