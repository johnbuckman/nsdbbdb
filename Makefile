.DEFAULT_GOAL := all

ifndef NAVISERVER
    NAVISERVER  = /usr/local/ns
endif

#
# Use of Berkeley DB vs. LMDB (Lightning Memory-Mapped Database Manager)
#
ifdef LMDB
    MODNAME = nsdblmdb
    CFLAGS  += -DLMDB=1
    MODLIBS += -llmdb
    MOD      =  nsdblmdb.so
else
    MODNAME = nsdbbdb
    MODLIBS += -ldb
    MOD      =  nsdbbdb.so
endif

#
# Were special include/load paths specified?
#
ifdef DBINCLUDE
    CFLAGS += -I$(DBINCLUDE)
endif
ifdef DBLIB
    MODLIBS    += -L$(DBLIB) -Wl,-rpath,$(DBLIB)
endif


#
# Objects to build.
#
MODOBJS  = nsdbbdb.o
MODLIBS  += -lnsdb

include  $(NAVISERVER)/include/Makefile.module

#
# Regression tests: start nsd from NAVISERVER with the freshly built
# driver. LMDB tests also use the mdb_stat tool of the LMDB distribution.
# TIMEOUT_PROG is GNU timeout; when empty, the tests look for timeout and
# then gtimeout (Homebrew coreutils on macOS).
#
TCLSH_PROG   ?= tclsh
MDB_STAT     ?= mdb_stat
TIMEOUT_PROG ?=

.PHONY: test
test: all
ifdef LMDB
	TIMEOUT_PROG='$(TIMEOUT_PROG)' $(TCLSH_PROG) tests/lmdb-readtxn.tcl $(NAVISERVER)/bin/nsd ./$(MOD) $(MDB_STAT)
else
	TIMEOUT_PROG='$(TIMEOUT_PROG)' $(TCLSH_PROG) tests/bdb-cursors.tcl $(NAVISERVER)/bin/nsd ./$(MOD)
endif

.PHONY: help
help:
	@printf '%s\n' \
	    'nsdbbdb targets:' \
	    '  all                  Build the selected driver (default)' \
	    '  install              Install the driver and README.md into NAVISERVER' \
	    '  install-module-docs  Install README.md only' \
	    '  clean                Remove build artifacts' \
	    '  help                 Show this help' \
	    '' \
	    'Build options:' \
	    '  LMDB=1               Use LMDB; produces nsdblmdb.so' \
	    '  LMDB unset or empty  Use Berkeley DB; produces nsdbbdb.so (default)' \
	    '  DBINCLUDE            Directory containing the database headers' \
	    '  DBLIB                Directory containing the database library' \
	    '  NAVISERVER           NaviServer installation directory' \
	    '  DESTDIR              Optional staging prefix for installation' \
	    '  Run make clean before switching database backends.' \
	    '' \
	    'Current values:' \
	    '  LMDB=$(LMDB)' \
	    '  MODNAME=$(MODNAME)' \
	    '  DBINCLUDE=$(DBINCLUDE)' \
	    '  DBLIB=$(DBLIB)' \
	    '  NAVISERVER=$(NAVISERVER)' \
	    '  DESTDIR=$(DESTDIR)' \
	    '  MODULE_DOC_DIR=$(MODULE_DOC_DIR)' \
	    '' \
	    'Examples:' \
	    '  make LMDB=1 DBINCLUDE=/opt/local/include DBLIB=/opt/local/lib/' \
	    '  make install LMDB=1 DBINCLUDE=/opt/local/include DBLIB=/opt/local/lib/' \
	    '  make install-module-docs LMDB=1' \
	    '  make test LMDB=1 MDB_STAT=/path/to/mdb_stat' \
	    '  make DBINCLUDE=/path/to/berkeley-db/include DBLIB=/path/to/berkeley-db/lib' \
	    '  make install DBINCLUDE=/path/to/berkeley-db/include DBLIB=/path/to/berkeley-db/lib' \
	    '  make install-module-docs'
