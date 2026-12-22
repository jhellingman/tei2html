#!/usr/bin/perl -w

# quotes.pl -- Do smart quotes stuff.

use v5.36;

use Getopt::Long;

my $accLetter = "(?:\\&[A-Za-z](?:acute|grave|circ|uml|cedil|tilde|slash|ring|dotb|macr|breve);)";
my $ligLetter = "(?:\\&[A-Za-z]{2}lig;)";
my $specLetter = "(?:\\&eth;|\\&ETH;|\\&thorn;|\\&THORN;|\\&alif;|\\&ayn;|\\&prime;)";
my $letter = "(?:\\w|[ÁáÀàÂâÄäÃãÅåÇçÉéÈèÊêËëÍíÌìÎîÏïÑñÓóÒòÔôÖöÕõØøÚúÙùÛûÜüİıÆæĞğŞşÿß]|$accLetter|$ligLetter|$specLetter)";

my $wordPattern = "($letter)+(([-']|&apos;)($letter)+)*";

my $tagPattern = "<[^<]*?>";
my $transPattern = "<(AR|BO|CY|FA|GR|SA|UR|HE|HI|SY|DV)>.*?<\\/(AR|BO|CY|GR|FA|SA|UR|HE|HI|SY|DV)>";
my $formulaPattern = "<formula.*?>.*?<\\/formula>";
my $commentPattern = "<!--.*?-->";
my $skipPattern = "(($transPattern)|($formulaPattern)|($commentPattern)|($tagPattern))";

my $commentStartPattern = "(<!--)";
my $commentEndPattern = "(-->)";

my $openDoubleQuote  = '&ldquo;';
my $closeDoubleQuote = '&rdquo;';
my $openSingleQuote  = '&lsquo;';
my $closeSingleQuote = '&rsquo;';

my $lang = 'en';

GetOptions(
    'lang=s'     => \$lang
);

if ($lang eq 'nl') {
    $openDoubleQuote = '&bdquo;';
    $openSingleQuote = '&sbquo;';
} elsif ($lang eq 'de') {
    $openDoubleQuote  = '&bdquo;';
    $closeDoubleQuote = '&ldquo;';
    $openSingleQuote  = '&sbquo;';
    $closeSingleQuote = '&lsquo;';
}

curlyQuoteText();

sub curlyQuoteText {
    while (<>) {
        my $remainder = $_;

        $remainder = disambiguateSingleQuotesWithTags($remainder);
       
        # Skip single-line comments, Math-formulas, and encoded non-Latin scripts.
        while ($remainder =~ /$skipPattern/) {
            my $fragment = $`;
            my $skip = $1;
            $remainder = $';
            print curlyQuoteFragment($fragment);
            print $skip;
        }

        $remainder = skipMultiLineComment($remainder);

        print curlyQuoteFragment($remainder);
    }
}


sub skipMultiLineComment($remainder) {
    if ($remainder =~ /$commentStartPattern/) {
        my $fragment = $`;
        my $skip = $1 . $';
        print curlyQuoteFragment($fragment);
        print $skip;

        while (<>) {
            my $commentLine = $_;
            if ($commentLine =~ /$commentEndPattern/) {
                my $skip = $` . $1;
                $remainder = $';
                print $skip;
                last;
            } else {
                print $commentLine;
            }
        }
    }
    return $remainder;
}


sub curlyQuoteFragment($fragment) {

    # open quotes
    $fragment =~ s/\"($wordPattern)/$openDoubleQuote$1/g;

    # close quotes
    $fragment =~ s/\"/$closeDoubleQuote/g;

    return disambiguateSingleQuotes($fragment);
}

sub disambiguateSingleQuotes($fragment) {

    # Around em-dash:
    $fragment =~ s/(&mdash;)'/$1$openSingleQuote/gi;
    $fragment =~ s/'(&mdash;)/$closeSingleQuote$1/gi;

    # After punctuation is most likely a close-quote:
    $fragment =~ s/([.,:;?!])'/$1$closeSingleQuote/gi;

    # [Dutch Articles] before stand-alone t, s, k, or n is most likely apostrophe:
    $fragment =~ s/(\s+)'([tskn] )/$1\&apos;$2/gi;
    $fragment =~ s/^'([tskn] )/\&apos;$1/gi;

    # [Abbreviated Years] Before exactly two digits is most likely an apostrophe:
    $fragment =~ s/'([0-9][0-9][^0-9])/\&apos;$1/gi;

    # [Feet or Minutes] after digits is most likely a prime:
    $fragment =~ s/([0-9])''(\s+)/$1\&Prime;$2/gi;
    $fragment =~ s/([0-9])'(\s+)/$1\&prime;$2/gi;

    # But if there is a space it is most likely an open-quote:
    $fragment =~ s/([.,:;?!]\s+)'($letter)/$1$openSingleQuote$2/gi;

    # After open brace is most likely open-quote:
    $fragment =~ s/([({])'/$1$openSingleQuote/gi;

    # Before close brace is most likely close-quote:
    $fragment =~ s/'([})])/$closeSingleQuote$1/gi;

    # Between letters is most likely apostrophe:
    $fragment =~ s/($letter)'($letter)/$1\&apos;$2/gi;

    # After space or at beginning of fragment is most likely open-quote:
    $fragment =~ s/(\s+)'($letter)/$1$openSingleQuote$2/gi;
    $fragment =~ s/^'($letter)/$openSingleQuote$1/gi;

    # After a letter, except s, it is most likely a close-quote:
    $fragment =~ s/([a-rt-zÁáÀàÂâÄäÃãÅåÇçÉéÈèÊêËëÍíÌìÎîÏïÑñÓóÒòÔôÖöÕõØøÚúÙùÛûÜüİıÆæĞğŞşÿß])'/$1$closeSingleQuote/gi;

    return $fragment;
}

sub disambiguateSingleQuotesWithTags($fragment) {

    # Around <hi>...</hi> markup:
    $fragment =~ s/( <hi\b[^<>]*?>)'($letter)/$1$openSingleQuote$2/gi;
    $fragment =~ s/( )'(<hi\b[^<>]*?>$letter)/$1$openSingleQuote$2/gi;

    $fragment =~ s/($letter<\/hi>)'( )/$1$closeSingleQuote$2/gi;
    $fragment =~ s/($letter)'(<\/hi> )/$1$closeSingleQuote$2/gi;

    return $fragment;
}
