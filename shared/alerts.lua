-- Settings page order and first-start defaults. The server applies the saved switch and pause for each kind.
return {
    { kind = 'shots', label = 'Shots fired', code = '10-71', priority = 1, on = true, cooldown = 45 },
    { kind = 'fight', label = 'Fight', code = '10-10', priority = 3, on = true, cooldown = 90 },
    { kind = 'explosion', label = 'Explosion', code = '10-70', priority = 1, on = true, cooldown = 60 },
    { kind = 'crash', label = 'Serious collision', code = '10-50', priority = 2, on = true, cooldown = 180 },
    { kind = 'armed', label = 'Armed person', code = '10-32', priority = 2, on = false, cooldown = 120 },
    { kind = 'reckless', label = 'Reckless driving', code = '10-55', priority = 3, on = false, cooldown = 180 },
}
