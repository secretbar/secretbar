#!/usr/bin/perl
# A browser for the tests of secret-passwords (056): the DevTools messages on fd 3 and 4, and the
# API of bridge.js with a file as the Passwords app. FB_DIR has the files; FB selects an error.
use strict;
use warnings;
use JSON::PP;
my ($dir, $mode) = ($ENV{FB_DIR}, $ENV{FB} // '');
sub slurp { open my $f, '<:raw', $_[0] or return ''; local $/; <$f> // '' }
sub put { open my $f, $_[2] // '>', "$dir/$_[0]" or die; print $f $_[1]; close $f }
put('argv', join("\n", @ARGV) . "\n");
put('pid', $$);
exit 0 if $mode eq 'dies';
open my $in, '<&=', 3 or die; open my $out, '>&=', 4 or die;
binmode $_ for $in, $out; select((select($out), $| = 1)[0]);
my $json = JSON::PP->new->utf8->canonical;
my $ext = 'chrome-extension://pejdijmoenmkgeppbflobdenhhabjlaj/worker.js';
my $asked = 0;
sub api {
  my ($name, @a) = @_;
  put('calls', "$name\n", '>>');
  my $db = decode_json(slurp("$dir/db.json") || '{}');
  if ($name eq 'hello' || $name eq 'startPairing') { return {} }
  if ($name eq 'finishPairing') { return $a[0] eq '123456' ? {} : die "wrong code\n" }
  my $key = "$a[0] $a[1]"; my $have = $db->{$key};
  return { status => 1 } if $mode eq 'locked';
  die "no session\n" if $mode eq 'timeout';
  if ($name eq 'compare') {
    return { status => 3, found => 0 } unless defined $have;
    return { status => 0, found => 1, same => $have eq $a[2] ? JSON::PP::true : JSON::PP::false };
  }
  if ($name eq 'push') {
    return { status => 5 } if $mode eq 'refuses';
    unless ($mode eq 'forgets') { $db->{$key} = $a[2]; put('db.json', encode_json($db)) }
    return { status => 0 };
  }
  return { status => 0, found => 2 } if $mode eq 'two';
  return defined $have ? { status => 0, found => 1, value => $have } : { status => 3, found => 0 };
}
while (defined(my $m = do { local $/ = "\0"; <$in> })) {
  $m =~ s/\0\z//; my $q = decode_json($m); my ($w, $p) = @{$q}{qw(method params)}; my %r;
  if ($w eq 'Extensions.loadUnpacked') {
    (my $base = $p->{path}) =~ s{/extension$}{};
    put('host.json', slurp("$base/profile/NativeMessagingHosts/com.apple.passwordmanager.json"));
    $r{id} = $mode eq 'other-id' ? 'x' : 'pejdijmoenmkgeppbflobdenhhabjlaj';
  } elsif ($w eq 'Target.getTargets') {
    $r{targetInfos} = $asked++ ? [{ type => 'service_worker', url => $ext, targetId => 't1' }] : [];
  } elsif ($w eq 'Target.attachToTarget') { $r{sessionId} = 's1' }
  elsif ($w eq 'Runtime.evaluate') { $r{result} = { objectId => 'o1' } }
  elsif ($w eq 'Runtime.callFunctionOn') {
    my ($name) = $p->{functionDeclaration} =~ /this\.(\w+)\(/;
    my $v = eval { { ok => api($name, map { $_->{value} } @{$p->{arguments}}) } };
    unless ($v) { chomp(my $e = $@); $v = { error => $e } }
    # characters here, the outer JSON makes the bytes
    $r{result} = { value => JSON::PP->new->canonical->encode($v) };
  }
  # an event first: the client must wait for its own answer
  print $out $json->encode({ method => 'Target.event', params => {} }), "\0";
  print $out $json->encode($mode eq 'error' ? { id => $q->{id}, error => { message => 'not allowed' } } : { id => $q->{id}, result => \%r }), "\0";
}
