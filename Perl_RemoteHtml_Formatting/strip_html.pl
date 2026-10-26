#!/usr/bin/perl
use strict;
use warnings;
use File::Spec;
use FindBin qw($Bin);
use JSON::PP ();

# Usage: perl strip_html.pl [--dry-run] [sessions_dir]
my $dry_run = grep { $_ eq '--dry-run' } @ARGV;
my @args    = grep { $_ ne '--dry-run' } @ARGV;
my $dir = $args[0] // File::Spec->catdir($Bin, 'sessions');

strip_html_from_session_files($dir, $dry_run);

# Removes every HTML tag/comment from the string values of each *.json file in $dir.
# Only the contents of JSON string literals are modified, so the original
# formatting, key order and encoding of the files are preserved.
sub strip_html_from_session_files {
    my ($dir, $dry_run) = @_;
    die "Directory not found: $dir\n" unless -d $dir;

    opendir(my $dh, $dir) or die "Cannot open $dir: $!\n";
    my @files = sort grep { /\.json\z/i && -f File::Spec->catfile($dir, $_) } readdir $dh;
    closedir $dh;

    my ($changed_files, $total_removed) = (0, 0);
    for my $name (@files) {
        my $path = File::Spec->catfile($dir, $name);

        open(my $in, '<:raw', $path) or die "Cannot read $path: $!\n";
        my $text = do { local $/; <$in> };
        close $in;

        my $removed = 0;
        $text =~ s{"((?:[^"\\]|\\.)*)"}{
            my $str = $1;
            $removed += _strip_tags(\$str);
            qq{"$str"};
        }gse;

        next unless $removed;

        # Make sure the result is still valid JSON before touching the file.
        eval { JSON::PP->new->decode($text); 1 }
            or die "Result for $path is not valid JSON, file left unchanged: $@";

        printf "%-20s %4d tag(s) removed\n", $name, $removed;
        $changed_files++;
        $total_removed += $removed;
        next if $dry_run;

        my $tmp = "$path.tmp";
        open(my $out, '>:raw', $tmp) or die "Cannot write $tmp: $!\n";
        print {$out} $text;
        close $out or die "Cannot close $tmp: $!\n";
        rename($tmp, $path) or die "Cannot replace $path: $!\n";
    }

    printf "%s%d tag(s) removed from %d of %d file(s).\n",
        ($dry_run ? '[dry run] ' : ''), $total_removed, $changed_files, scalar @files;
    return $total_removed;
}

# Strips HTML tags from a raw (still JSON-escaped) string; returns the count removed.
sub _strip_tags {
    my ($ref) = @_;
    my $lt = qr/(?:<|\\u003[cC])/;
    my $gt = qr/(?:>|\\u003[eE])/;
    my $n = 0;
    $n += $$ref =~ s{$lt!--.*?--$gt}{}gs;                                  # <!-- comments -->
    $n += $$ref =~ s{$lt/?[A-Za-z][A-Za-z0-9:-]*(?:\s(?:(?!$gt).)*?)?/?$gt}{}gs; # <tag attr="..."> </tag> <br/>
    return $n;
}
