function fail(msg) {
    if (!bad)
        print "config parser: " msg > "/dev/stderr"
    bad = 1
}

function tokenize(s,    i,c,j,v,e,k,closed) {
    i = 1

    while (i <= length(s) && !bad) {
        c = substr(s, i, 1)

        if (c ~ /[[:space:]]/) {
            i++
            continue
        }

        if (index("{}[]:,", c)) {
            tt[++nt] = c
            tv[nt] = c
            i++
            continue
        }

        if (c == "\"") {
            i++
            v = ""
            closed = 0

            while (i <= length(s)) {
                c = substr(s, i, 1)

                if (c == "\"") {
                    closed = 1
                    i++
                    break
                }

                if (c == "\\") {
                    e = substr(s, i + 1, 1)

                    if (e == "\"" || e == "\\" || e == "/" ||
                        e == "b" || e == "f" || e == "n" ||
                        e == "r" || e == "t") {
                        v = v c e
                        i += 2
                        continue
                    }

                    if (e == "u") {
                        k = substr(s, i + 2, 4)

                        if (length(k) != 4 || k !~ /^[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$/) {
                            fail("invalid Unicode escape")
                            return
                        }

                        v = v substr(s, i, 6)
                        i += 6
                        continue
                    }

                    fail("invalid string escape")
                    return
                }

                if (c ~ /[[:cntrl:]]/) {
                    fail("unescaped control character in string")
                    return
                }

                v = v c
                i++
            }

            if (!closed) {
                fail("unterminated JSON string")
                return
            }

            tt[++nt] = "S"
            tv[nt] = v
            continue
        }

        j = i

        while (i <= length(s)) {
            c = substr(s, i, 1)

            if (c ~ /[[:space:]]/ || index("{}[]:,\"", c))
                break

            i++
        }

        if (i == j) {
            fail("invalid JSON token")
            return
        }

        tt[++nt] = "L"
        tv[nt] = substr(s, j, i - j)
    }
}

function parse_value(    v) {
    if (bad) return

    if (pos > nt) {
        fail("unexpected end of JSON")
        return
    }

    if (tv[pos] == "{") {
        parse_generic_object()
        return
    }

    if (tv[pos] == "[") {
        parse_generic_array()
        return
    }

    if (tt[pos] == "S") {
        pos++
        return
    }

    if (tt[pos] == "L") {
        v = tv[pos]

        if (v == "true" || v == "false" || v == "null" ||
            v ~ /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) {
            pos++
            return
        }

        fail("invalid JSON primitive: " v)
        return
    }

    fail("expected JSON value")
}

function parse_generic_object(    key,oid) {
    pos++
    oid = ++object_id

    if (tv[pos] == "}") {
        pos++
        return
    }

    while (pos <= nt && !bad) {
        if (tt[pos] != "S") {
            fail("expected object property name")
            return
        }

        key = tv[pos++]

        if (seen_property[oid SUBSEP key]++) {
            fail("duplicate JSON object property: " key)
            return
        }

        if (tv[pos] != ":") {
            fail("expected colon after object property")
            return
        }

        pos++
        parse_value()

        if (bad) return

        if (tv[pos] == ",") {
            pos++

            if (tv[pos] == "}") {
                fail("trailing comma in object")
                return
            }

            continue
        }

        if (tv[pos] == "}") {
            pos++
            return
        }

        fail("expected comma or closing brace")
        return
    }

    if (!bad) fail("unclosed JSON object")
}

function parse_generic_array() {
    pos++

    if (tv[pos] == "]") {
        pos++
        return
    }

    while (pos <= nt && !bad) {
        parse_value()

        if (bad) return

        if (tv[pos] == ",") {
            pos++
            continue
        }

        if (tv[pos] == "]") {
            pos++
            return
        }

        fail("expected comma or closing bracket")
        return
    }

    if (!bad) fail("unclosed JSON array")
}

function validate_name(v) {
    if (v !~ /^[A-Za-z0-9][A-Za-z0-9._-]*$/) {
        fail("invalid config name: " v)
        return 0
    }

    return 1
}

function validate_source(v,    n,a,i) {
    if (v !~ /^[A-Za-z0-9._\/-]+$/ ||
        substr(v, 1, 1) == "/" ||
        substr(v, length(v), 1) == "/" ||
        index(v, "//")) {
        fail("invalid relative source path: " v)
        return 0
    }

    n = split(v, a, "/")

    for (i = 1; i <= n; i++) {
        if (a[i] == "." || a[i] == ".." || a[i] == "") {
            fail("unsafe source path: " v)
            return 0
        }
    }

    return 1
}

function validate_target(v,    n,a,i) {
    if (v !~ /^\/[A-Za-z0-9._\/-]+$/ ||
        v == "/" ||
        substr(v, length(v), 1) == "/" ||
        index(v, "//")) {
        fail("invalid absolute target path: " v)
        return 0
    }

    n = split(v, a, "/")

    for (i = 2; i <= n; i++) {
        if (a[i] == "." || a[i] == ".." || a[i] == "") {
            fail("unsafe target path: " v)
            return 0
        }
    }

    return 1
}

function validate_version(v) {
    if (v !~ /^[A-Za-z0-9][A-Za-z0-9._+-]*$/) {
        fail("invalid config version: " v)
        return 0
    }

    return 1
}

function parse_config_object(    key,value,oid) {
    pos++
    oid = ++object_id

    name = ""
    source = ""
    target = ""
    version = ""
    readonly = "true"

    if (tv[pos] == "}") {
        fail("empty config_files entry")
        return
    }

    while (pos <= nt && !bad) {
        if (tt[pos] != "S") {
            fail("expected config property name")
            return
        }

        key = tv[pos++]

        if (tv[pos] != ":") {
            fail("expected colon after config property")
            return
        }

        pos++

        if (seen_property[oid SUBSEP key]++) {
            fail("duplicate config property: " key)
            return
        }

        if (key == "name" || key == "source" ||
            key == "target" || key == "version") {

            if (tt[pos] != "S") {
                fail(key " must be a JSON string")
                return
            }

            value = tv[pos++]

            if (index(value, "\\")) {
                fail("escaped characters are not allowed in " key)
                return
            }

            if (key == "name") name = value
            else if (key == "source") source = value
            else if (key == "target") target = value
            else if (key == "version") version = value

        } else if (key == "readonly") {

            if (tt[pos] != "L" ||
                (tv[pos] != "true" && tv[pos] != "false")) {
                fail("readonly must be a JSON boolean")
                return
            }

            readonly = tv[pos++]

        } else {
            parse_value()
        }

        if (bad) return

        if (tv[pos] == ",") {
            pos++

            if (tv[pos] == "}") {
                fail("trailing comma in config object")
                return
            }

            continue
        }

        if (tv[pos] == "}") {
            pos++
            break
        }

        fail("expected comma or closing brace in config object")
        return
    }

    if (bad) return

    if (name == "" || source == "" ||
        target == "" || version == "") {
        fail("name, source, target and version are required")
        return
    }

    if (!validate_name(name)) return
    if (!validate_source(source)) return
    if (!validate_target(target)) return
    if (!validate_version(version)) return

    if (config_names[name]) {
        fail("duplicate config name: " name)
        return
    }

    if (config_targets[target]) {
        fail("duplicate config target: " target)
        return
    }

    config_names[name] = 1
    config_targets[target] = 1

    rows[++row_count] = name "|" source "|" target "|" version "|" readonly
}

function parse_config_array() {
    if (tv[pos] != "[") {
        fail("resources.config_files must be an array")
        return
    }

    pos++

    if (tv[pos] == "]") {
        pos++
        return
    }

    while (pos <= nt && !bad) {
        if (tv[pos] != "{") {
            fail("each config_files entry must be an object")
            return
        }

        parse_config_object()

        if (bad) return

        if (tv[pos] == ",") {
            pos++

            if (tv[pos] == "]") {
                fail("trailing comma in config_files")
                return
            }

            continue
        }

        if (tv[pos] == "]") {
            pos++
            return
        }

        fail("expected comma or closing bracket in config_files")
        return
    }

    if (!bad) fail("unclosed config_files array")
}

function parse_resources(    key,oid) {
    if (tv[pos] != "{") {
        fail("resources must be an object")
        return
    }

    pos++
    oid = ++object_id

    if (tv[pos] == "}") {
        pos++
        return
    }

    while (pos <= nt && !bad) {
        if (tt[pos] != "S") {
            fail("expected resources property name")
            return
        }

        key = tv[pos++]

        if (seen_property[oid SUBSEP key]++) {
            fail("duplicate resources property: " key)
            return
        }

        if (tv[pos] != ":") {
            fail("expected colon in resources")
            return
        }

        pos++

        if (key == "config_files") {
            parse_config_array()
        } else {
            parse_value()
        }

        if (bad) return

        if (tv[pos] == ",") {
            pos++

            if (tv[pos] == "}") {
                fail("trailing comma in resources")
                return
            }

            continue
        }

        if (tv[pos] == "}") {
            pos++
            return
        }

        fail("expected comma or closing brace in resources")
        return
    }

    if (!bad) fail("unclosed resources object")
}

function parse_root(    key,oid) {
    if (tv[pos] != "{") {
        fail("root must be an object")
        return
    }

    pos++
    oid = ++object_id

    if (tv[pos] == "}") {
        pos++
        if (pos <= nt) fail("unexpected content after root object")
        return
    }

    while (pos <= nt && !bad) {
        if (tt[pos] != "S") {
            fail("expected root property name")
            return
        }

        key = tv[pos++]

        if (seen_property[oid SUBSEP key]++) {
            fail("duplicate root property: " key)
            return
        }

        if (tv[pos] != ":") {
            fail("expected colon in root")
            return
        }

        pos++

        if (key == "resources") {
            parse_resources()
        } else {
            parse_value()
        }

        if (bad) return

        if (tv[pos] == ",") {
            pos++

            if (tv[pos] == "}") {
                fail("trailing comma in root")
                return
            }

            continue
        }

        if (tv[pos] == "}") {
            pos++
            break
        }

        fail("expected comma or closing brace in root")
        return
    }

    if (bad) return

    if (pos <= nt) {
        fail("unexpected content after root object")
        return
    }

    if (tv[pos-1] != "}") {
        fail("unclosed root object")
        return
    }
}

{
    data = data $0 "\n"
}

END {
    tokenize(data)

    if (!bad) {
        pos = 1
        parse_root()
    }

    if (!bad) {
        for (i = 1; i <= row_count; i++)
            print rows[i]
    }

    if (bad) exit 1
}