#!/usr/bin/perl
use strict;
use warnings;
use DynaLoader;

my ($library, $action, $command) = @ARGV;
die "missing library\n" unless defined $library;
die "invalid action\n"
  unless defined $action && ($action eq 'snapshot' || $action eq 'command');

$ENV{NOTCHDROP_MEDIA_COMMAND} = $command if defined $command;
my $handle = DynaLoader::dl_load_file($library, 0)
  or die "could not load media bridge\n";
my $name = $action eq 'snapshot' ? 'notchdrop_snapshot' : 'notchdrop_command';
my $symbol = DynaLoader::dl_find_symbol($handle, $name)
  or die "missing media bridge function\n";
DynaLoader::dl_install_xsub("main::invoke", $symbol);
invoke();
