#
# Berkeley DB: finishing a read must release the cursor even when the
# application keeps the pooled handle. Use the configuration from issue #10.
#
if {[llength $argv] != 2} {
    puts stderr "usage: tclsh [info script] /path/to/nsd /path/to/nsdbbdb.so"
    exit 2
}
lassign $argv nsd module
set nsd [file normalize $nsd]
set module [file normalize $module]

set programs {timeout gtimeout}
if {[info exists env(TIMEOUT_PROG)] && $env(TIMEOUT_PROG) ne ""} {
    set programs [list $env(TIMEOUT_PROG)]
}
set timeoutprog ""
foreach program $programs {
    set timeoutprog [lindex [auto_execok $program] 0]
    if {$timeoutprog ne ""} {break}
}
if {$timeoutprog eq ""} {
    puts stderr "no timeout program found; install GNU coreutils or set TIMEOUT_PROG"
    exit 2
}

set dir [file normalize [file join [pwd] tests-tmp-bdb-[pid]]]
file mkdir $dir
set cfg [file join $dir nsd.cfg]
set f [open $cfg w]
puts $f [join [list \
    "ns_section ns/parameters {" \
    [list ns_param home [file dirname [file dirname $nsd]]] \
    [list ns_param systemlog [file join $dir nsd.log]] \
    [list ns_param pidfile [file join $dir nsd.pid]] \
    "}" \
    "ns_section ns/servers { ns_param test test }" \
    [list ns_section ns/server/test [list ns_param serverdir $dir]] \
    "ns_section ns/server/test/modules { ns_param nsdb nsdb.so }" \
    "ns_section ns/server/test/db { ns_param pools p }" \
    [list ns_section ns/db/drivers [list ns_param bdb $module]] \
    "ns_section ns/db/driver/bdb {" \
    [list ns_param home [file join $dir db]] \
    "    ns_param dbflags onlycommitted" \
    "    ns_param envflags nolog,notxn" \
    "}" \
    "ns_section ns/db/pools { ns_param p p }" \
    "ns_section ns/db/pool/p {" \
    "    ns_param driver bdb" \
    "    ns_param datasource btree:t.db" \
    "    ns_param connections 3" \
    "}"] \n]
close $f

set script {
    proc keys {db} {
        set row [ns_db select $db CURSOR]
        set keys {}
        while {[ns_db getrow $db $row]} {
            lappend keys [string trimright [ns_set value $row 0] \u0000]
        }
        return $keys
    }
    proc expect {actual expected} {
        if {$actual ne $expected} {error "expected <$expected>, got <$actual>"}
    }

    if {[catch {
        lassign [ns_db gethandle p 2] writer reader
        foreach key {a b c} {ns_db dml $writer "PUT $key\n$key"}

        # Both handles stay checked out. No intervening flush or new
        # statement on the reader is allowed to hide a stale cursor.
        expect [keys $writer] {a b c}
        expect [keys $reader] {a b c}
        ns_db dml $writer {DEL b}
        expect [keys $reader] {a c}
        ns_db dml $writer TRUNCATE
        expect [keys $reader] {}
        ns_db dml $writer "PUT d\nvalue"

        # CHECK's result contains only a status; a write must be possible
        # while that row is pending on another handle.
        set row [ns_db select $reader {CHECK d}]
        ns_db dml $writer {DEL d}
        expect [ns_db getrow $reader $row] 1
        expect [ns_db getrow $reader $row] 0
        expect [keys $writer] {}

        ns_db releasehandle $reader
        ns_db releasehandle $writer
    } message options]} {
        puts stderr [dict get $options -errorinfo]
        exit 1
    }
    puts "PASS Berkeley DB closes finished cursors"
    ns_shutdown
}
if {[catch {exec $timeoutprog -k 2 10 $nsd -c -d -t $cfg << $script 2>@1} output]
    || [lsearch -exact [split $output \n] "PASS Berkeley DB closes finished cursors"] < 0} {
    puts stderr "FAIL Berkeley DB cursor test (logs in $dir)\n$output"
    exit 1
}
puts "PASS Berkeley DB closes finished cursors"
file delete -force $dir
