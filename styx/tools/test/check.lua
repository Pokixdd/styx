local T = { fails = 0 }

function T.check(name, condition, detail)
    io.stdout:write(string.format("%s %s%s\n", condition and "PASS" or "FAIL", name,
        condition and "" or ("  -> " .. tostring(detail))))
    if not condition then T.fails = T.fails + 1 end
end

function T.done()
    io.stdout:write(string.format("\n%d failed\n", T.fails))
    os.exit(T.fails == 0 and 0 or 1)
end

return T
