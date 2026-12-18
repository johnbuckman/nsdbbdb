#
# Regression tests for LMDB named databases (one named database per pool).
#
# Usage:
#     tclsh tests/lmdb-named.tcl /path/to/nsd /path/to/nsdblmdb.so
#
# Each case starts nsd in command mode (-c) with its own configuration and
# a fresh LMDB environment, feeds it a script on stdin and checks what the
# script prints. Exits 0 when every case passes.
#

if {[llength $argv] != 2} {
    puts stderr "usage: tclsh [info script] /path/to/nsd /path/to/nsdblmdb.so"
    exit 2
}
lassign $argv nsd module
set module [file normalize $module]
set root [file normalize [file join [pwd] tests-tmp-[pid]]]
file mkdir $root
set failures 0

#
# Write a configuration file for nsd. "driver" is extra content for the
# driver section ns/db/driver/lmdb, and "pools" a dict of pool name ->
# datasource.
#
proc config {dir driver pools} {
    global module nsd
    set L [list]
    lappend L "ns_section ns/parameters {" \
        "    ns_param home [file dirname [file dirname [file normalize $nsd]]]" \
        "    ns_param logdir $dir" \
        "    ns_param systemlog $dir/nsd.log" \
        "    ns_param pidfile $dir/nsd.pid" \
        "}" \
        "ns_section ns/servers { ns_param test test }" \
        "ns_section ns/server/test { ns_param serverdir $dir }" \
        "ns_section ns/server/test/modules { ns_param nsdb nsdb.so }" \
        "ns_section ns/server/test/db { ns_param pools [join [dict keys $pools] ,] }" \
        "ns_section ns/db/drivers { ns_param lmdb $module }" \
        "ns_section ns/db/driver/lmdb {" \
        "    ns_param home $dir/env" \
        "    ns_param mapsize 16MB" \
        "    $driver" \
        "}" \
        "ns_section ns/db/pools {"
    foreach name [dict keys $pools] {
        lappend L "    ns_param $name $name"
    }
    lappend L "}"
    dict for {name ds} $pools {
        lappend L "ns_section ns/db/pool/$name {" \
            "    ns_param driver lmdb" \
            "    ns_param datasource \"$ds\"" \
            "    ns_param connections 2" \
            "}"
    }
    set f [open $dir/nsd.cfg w]
    puts $f [join $L \n]
    close $f
    return $dir/nsd.cfg
}

#
# Run a Tcl script inside nsd and return the lines it printed with "out"
# (nsd's own log lines go to the same stream and are dropped).
#
proc run {cfg script} {
    global nsd
    set in "proc out {s} {puts R:\$s}\n$script\nns_shutdown\n"
    catch {exec $nsd -c -d -t $cfg << $in 2>@1} output
    set lines {}
    foreach line [split $output \n] {
        if {[string match R:* $line]} {
            lappend lines [string range $line 2 end]
        }
    }
    if {[llength $lines] == 0} {
        return "NO OUTPUT: $output"
    }
    return [join $lines \n]
}

proc check {name got expected} {
    global failures
    if {$got eq $expected} {
        puts "PASS $name"
    } else {
        incr failures
        puts "FAIL $name\n  expected: $expected\n  got:      $got"
    }
}

# Helpers available inside nsd.
set helpers {
    proc put {pool key value} {
        set db [ns_db gethandle $pool]
        ns_db dml $db "PUT $key\n$value"
        ns_db releasehandle $db
    }
    proc get {pool key} {
        set db [ns_db gethandle $pool]
        set row [ns_db 0or1row $db "GET $key"]
        set v [expr {$row eq "" ? "-" : [ns_set value $row 0]}]
        ns_db releasehandle $db
        return $v
    }
    proc truncate {pool} {
        set db [ns_db gethandle $pool]
        ns_db dml $db "TRUNCATE"
        ns_db releasehandle $db
    }
    proc opens {pool} {
        if {[catch {ns_db releasehandle [ns_db gethandle $pool]}]} {
            return refused
        }
        return ok
    }
}

#
# 1. maxdbs alone reserves capacity only: an environment written without
#    maxdbs is still read from the unnamed database once maxdbs is set,
#    even by pools whose datasource names a database.
#
set dir $root/maxdbs-only; file mkdir $dir
set cfg [config $dir "" {one btree:one two two}]
run $cfg "$helpers\nput one k0 v0"
set cfg [config $dir "ns_param maxdbs 4" {one btree:one two two}]
check "maxdbs alone keeps pools on the unnamed database" \
    [run $cfg "$helpers\nout \[get one k0\]/\[get two k0\]\nput one k1 v1\nout \[get two k1\]"] \
    "v0/v0\nv1"

#
# 2. nameddatabases without a positive maxdbs: the driver does not load.
#
set dir $root/no-maxdbs; file mkdir $dir
set cfg [config $dir "ns_param nameddatabases true" {one btree:one}]
check "nameddatabases requires maxdbs" \
    [run $cfg "$helpers\nout \[opens one\]"] refused

#
# 3. Named mode refuses a pool with an empty datasource (and one with just
#    "btree:"), while pools with a name work.
#
set dir $root/empty-ds; file mkdir $dir
set cfg [config $dir "ns_param nameddatabases true; ns_param maxdbs 4" \
             {one btree:one empty "" bare btree:}]
check "named mode rejects an empty datasource" \
    [run $cfg "$helpers\nout \[opens empty\]/\[opens bare\]/\[opens one\]"] \
    "refused/refused/ok"

#
# 4. Named databases are separate, and truncating one leaves the other
#    intact.
#
set dir $root/truncate; file mkdir $dir
set cfg [config $dir "ns_param nameddatabases true; ns_param maxdbs 4" \
             {one btree:one two two}]
check "named databases are separate; TRUNCATE one keeps the other" \
    [run $cfg "$helpers
        put one a 1
        put two b 2
        out \[get one a\]/\[get one b\]/\[get two a\]/\[get two b\]
        truncate one
        out \[get one a\]/\[get two b\]"] \
    "1/-/-/2\n-/2"

if {$failures == 0} {
    file delete -force $root
    puts "all tests passed"
} else {
    puts "$failures test(s) failed; logs in $root"
}
exit [expr {$failures != 0}]
