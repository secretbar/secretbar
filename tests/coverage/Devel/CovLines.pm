# Line coverage of one perl script (056): perl -d:CovLines. Perl itself marks the lines that can
# run: an entry of the source array that is not 0 as a number has a statement.
package Devel::CovLines;
package DB;
our (%hit, $out);
sub DB { my (undef, $f, $l) = caller; $hit{$l} = 1 if $f eq $0; }
END {
  if ($out = $ENV{COV_PERL_OUT}) {
    no strict 'refs';
    my $src = \@{"main::_<$0"};
    no warnings 'numeric';
    my $all = join ' ', grep { defined $src->[$_] && $src->[$_] != 0 } 1 .. $#$src;
    if (open my $f, '>>', $out) { syswrite $f, "all $all\nhit " . join(' ', sort { $a <=> $b } keys %hit) . "\n"; }
  }
}
1;
