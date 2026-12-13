BEGIN {
    print "Median elapsed milliseconds per document. Ratios are eager time / lazy time."
    printf "%-12s %9s %9s %8s %9s %9s %8s %9s %9s %8s\n", "fixture","parse E","parse L","ratio","select E","select L","ratio","walk E","walk L","ratio"
}
/^#/ { next }
$3=="eager" { eager=$4 }
$3=="lazy" {
    if ($2 ~ /^rows/) {
        rows = rows sprintf("%-10s %2s%%  %9.3f %9.3f %7.2fx\n",$1,substr($2,5),eager/1000,$4/1000,eager/$4)
        next
    }
    if ($2=="parse") printf "%-12s", $1
    printf " %9.3f %9.3f %7.2fx",eager/1000,$4/1000,eager/$4
    if ($2=="walk") print ""
}
END {
    print "\nParse and walk the first fraction of rows"
    print "fixture    rows    eager ms   lazy ms    ratio"
    printf "%s",rows
}
