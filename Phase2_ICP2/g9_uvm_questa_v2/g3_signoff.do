# -----------------------------------------------------------------------------
# g3_signoff.do: the whole grade 3 sign-off run in one command (23 Dec).
#
#   cd H:/Downloads/ICP2_V3/ICP_2/Phase2_ICP2/g9_uvm_questa_v2
#   do g3_signoff.do
#
#   1. regression_v3.do    7 directed tests + g9_random_test x4 (11 runs)
#   2. regression_cr2.do   g9_cr2_test, 10 seeds, depth 128 and 512 (5 each),
#                          merges in the directed regression from step 1
#   3. 6 aimed-reset runs  (L6 stall, L7 stall, FC_WAIT x2, CONV_ROUND1 x2)
#   4. merges 2 + 3 into results/g3_signoff_<date>_<time>/g3_final.ucdb and
#      writes g3_functional.txt, g3_code.txt, g3_assertions.txt, html/ there
#
# No folder names to type: every step finds the folders it needs itself.
# Takes about 1 to 1.5 hours.
# -----------------------------------------------------------------------------
set G3_START [clock seconds]
set G3_STAMP [clock format $G3_START -format %Y%m%d_%H%M%S]

# 1 + 2
do regression_v3.do
do regression_cr2.do

# 3
set G3_AIMED {CR_RST_L6_STALL CR_RST_L7_STALL CR_RST_FC_WAIT CR_RST_FC_WAIT CR_RST_CONV_ROUND1 CR_RST_CONV_ROUND1}
foreach tgt $G3_AIMED {
    do run_cr2.do g9_cr2_test fixed random no 128 20 +CR_RST=$tgt
}
catch {quit -sim}

# 4: newest random regression (it already holds the directed one) + the
#    aimed runs made since this script started
set G3_CR2 [lindex [lsort [glob -type d results/regression_cr2_fixed_*]] end]
set G3_UCDBS [list $G3_CR2/merged.ucdb]
foreach d [glob -nocomplain -type d results/cr2_s*_d128_no_*] {
    if {[file mtime $d] >= $G3_START} {
        foreach u [glob -nocomplain $d/*.ucdb] { lappend G3_UCDBS $u }
    }
}
set G3_OUT results/g3_signoff_$G3_STAMP
file mkdir $G3_OUT
echo "Merging [llength $G3_UCDBS] databases into $G3_OUT/g3_final.ucdb:"
foreach u $G3_UCDBS { echo "   $u" }
vcover merge -out $G3_OUT/g3_final.ucdb {*}$G3_UCDBS
vcover report -details -cvg -output $G3_OUT/g3_functional.txt $G3_OUT/g3_final.ucdb
vcover report -code bcesf -output $G3_OUT/g3_code.txt $G3_OUT/g3_final.ucdb
vcover report -details -assert -directive -output $G3_OUT/g3_assertions.txt $G3_OUT/g3_final.ucdb
vcover report -html -details -output $G3_OUT/html $G3_OUT/g3_final.ucdb
file copy -force [lindex [lsort [glob -type d results/regression_v3_fixed_*]] end]/summary.txt $G3_OUT/summary_directed.txt
file copy -force $G3_CR2/summary.txt $G3_OUT/summary_random.txt

echo ""
echo "================ GRADE 3 SIGN-OFF ================"
echo "Expected: [expr {[llength $G3_UCDBS] - 1}] aimed runs merged (should be 6)"
echo "Send these from $G3_OUT :"
echo "   g3_functional.txt g3_code.txt g3_assertions.txt summary_directed.txt summary_random.txt"
echo "=================================================="
