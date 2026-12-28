#!/usr/bin/env perl
use strict;
use warnings;
use Getopt::Long;

my $plain_css = 0;
GetOptions('css|c' => \$plain_css) or die "Usage: $0 [--css|-c] [file]\n";

# Auto-detect .css file extension if a filename was passed on the command line
if (!$plain_css && @ARGV && $ARGV[0] =~ /\.css$/i) {
    $plain_css = 1;
}

# Slurp the entire input file (or STDIN)
local $/ = undef;
my $content = <>;
die "No input provided\n" unless defined $content;

my %vars;

my $VAR_CALL_RE = qr/
    var\(
        \s* (--[a-zA-Z0-9_-]+) \s*
        (?: , \s* (
            (?:
                [^()]+
                |
                \( (?: [^()]+ | (?0) )* \)
            )*
        ) )?
    \)
/x;

my $MEDIA_BLOCK_RE = qr/
    \@media \b [^{]*
    ( \{
        (?:
            [^{}]+
            |
            (?1)
        )*
    \} )
    \s*
/xis;

sub extract_root_vars {
    my ($block) = @_;

    $block =~ s/\/\*.*?\*\///gs; # Strip CSS comments
    while ($block =~ /(--[a-zA-Z0-9_-]+)\s*:\s*([^;]+?)\s*(?:;|$)/g) {
        $vars{$1} = $2;
    }

    return ""; # Strip :root for CSS 2.1 compliance
}

sub lookup_var {
    my ($name, $fallback, $seen) = @_;

    if ($seen->{$name}) {
        warn "Warning: Circular CSS variable reference detected for '$name'\n";
        return "var($name)";
    }
    if (exists $vars{$name}) {
        my %next_seen = (%$seen, $name => 1);
        return resolve_vars($vars{$name}, \%next_seen);
    }
    if (defined $fallback) {
        $fallback =~ s/^\s+|\s+$//g;
        return resolve_vars($fallback, $seen);
    }

    warn "Warning: Undefined CSS variable '$name' with no fallback\n";
    return "var($name)";
}

sub resolve_vars {
    my ($text, $seen) = @_;
    $seen ||= {};

    $text =~ s/$VAR_CALL_RE/lookup_var($1, $2, $seen)/ge;

    return $text;
}

sub remove_media_queries {
    my ($css) = @_;
    $css =~ s/$MEDIA_BLOCK_RE//g;
    return $css;
}

sub process_style_block {
    my ($css) = @_;

    $css = remove_media_queries($css);
    $css =~ s/:root\s*\{([^}]*)\}\s*/extract_root_vars($1)/gise;
    $css = resolve_vars($css);

    return $css;
}

sub process_head {
    my ($head_open, $head_body, $head_close) = @_;

    $head_body =~ s/(<style\b[^>]*>)(.*?)(<\/style>)/$1 . process_style_block($2) . $3/gise;
    return $head_open . $head_body . $head_close;
}


if ($plain_css) {
    $content = process_style_block($content);
} else {
    # Only target <style> blocks located inside <head>...</head>
    $content =~ s/(<head\b[^>]*>)(.*?)(<\/head>)/process_head($1, $2, $3)/gise;
}

print $content;
