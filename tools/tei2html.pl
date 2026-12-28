#!/usr/bin/perl -w

# tei2html.pl -- process a TEI file.

use v5.36;

use Cwd qw(abs_path getcwd);
use DateTime;
use Digest::SHA qw(sha256_hex);
use File::Basename;
use File::Copy qw(move copy);
use File::Copy::Recursive qw(dircopy);
use File::Path qw(make_path remove_tree);
use File::stat;
use File::Temp qw(mktemp tempfile);
use File::Which;
use FindBin qw($Bin);
use Getopt::Long qw(:config no_ignore_case);
use Math::Round;
use XML::XPath;

use SgmlSupport qw/utf2numericEntities translateEntity/;

#==============================================================================
# Arguments and default values

my $atSize              = 1;
my $clean               = 0;
my $configurationFile   = "tei2html.config";
my $customOption        = "";
my $customStylesheet    = "custom.css"; # Deprecated: use CSS in a tagsDecl instead.
my $debug               = 0;
my $epubVersion         = "3.0.1";
my $explicitMakeText    = 0;
my $force               = 0;

my $kwicCaseSensitive   = "no";
my $kwicLanguages       = "";
my $kwicMixup           = "";
my $kwicSort            = "";
my $kwicVariants        = 1;
my $kwicWords           = "";
my $kwicNoCommonWords   = 0;

my $txtBorderStyle      = 0;
my $txtUseItalics       = 0;
my $txtCenterTables     = 0;

my $makeEpub            = 0;
my $makeHeatMap         = 0;
my $makeHtml            = 0;
my $makeHtml5           = 0;
my $makeKwic            = 0;
my $makeP5              = 0;
my $makePdf             = 0;
my $makePGTEI           = 0;
my $makeSQL             = 0;
my $makeText            = 0;
my $makeWordlist        = 0;
my $makeXML             = 0;
my $makeZip             = 0;
my $makeAsciiDoc        = 0;
my $makeReadme          = 0;
my $makeMetadata        = 0;

my $noTranscription     = 0;
my $noTranscriptionPopups = 0;
my $pageWidth           = 72;
my $profile             = 0;
my $runChecks           = 0;
my $showHelp            = 0;
my $trace               = 0;
my $useTidy             = 0;
my $useUnicode          = 0;
my $logLevel            = 3;    # 1: Error; 2: Warning; 3: Info; 4: Trace.

GetOptions(
    '5' => \$makeP5,
    'e' => \$makeEpub,
    'f' => \$force,
    'h' => \$makeHtml,
    'k' => \$makeKwic,
    'p' => \$makePdf,
    'q' => \$showHelp,
    'r' => \$makeWordlist,
    't' => \$explicitMakeText,
    'u' => \$useUnicode,
    'v' => \$runChecks,
    'x' => \$makeXML,
    'z' => \$makeZip,

    'C=s' => \$configurationFile,
    'c=s' => \$customStylesheet,
    'i=i' => \$atSize,
    's=s' => \$customOption,
    'w=i' => \$pageWidth,
    'l=i' => \$logLevel,

    'adoc' => \$makeAsciiDoc,
    'readme' => \$makeReadme,
    'metadata' => \$makeMetadata,
    'clean' => \$clean,
    'debug' => \$debug,
    'epubversion=s' => \$epubVersion,
    'heatmap' => \$makeHeatMap,
    'help' => \$showHelp,
    'html5' => \$makeHtml5,

    'kwiclang=s' => \$kwicLanguages,
    'kwicword=s' => \$kwicWords,
    'kwicwords=s' => \$kwicWords,
    'kwicsort=s' => \$kwicSort,
    'kwiccasesensitive=s' => \$kwicCaseSensitive,
    'kwicmixup=s' => \$kwicMixup,
    'kwicvariants=i' => \$kwicVariants,
    'kwicnocommonwords' => \$kwicNoCommonWords,

    'txtborderstyle=i' => \$txtBorderStyle,
    'txtuseitalics=i' => \$txtUseItalics,
    'txtcentertables=i' => \$txtCenterTables,

    'notranscription' => \$noTranscription,
    'notranscriptions' => \$noTranscription,
    'notranscriptionpopups' => \$noTranscriptionPopups,
    'pagewidth=i' => \$pageWidth,
    'profile' => \$profile,
    'pgtei' => \$makePGTEI,
    'sql' => \$makeSQL,
    'tidy'=> \$useTidy,
    'trace' => \$trace
    );


my $inputFile = defined $ARGV[0] ? $ARGV[0] : '';


my $helpText = <<'END_OF_HELP_TEXT';
tei2html.pl -- process a TEI file to produce plain text, HTML, and ePub output

Usage: tei2html.pl [-options] <inputfile.tei>

Options:

    5         Convert XML output to P5 format.
    e         Produce ePub output.
    f         Force generation of output file, even if it is newer than input.
    h         Produce HTML output.
    k         Produce KWIC index.
    p         Produce PDF output.
    q         Print this help and exit.
    r         Produce word-usage report.
    t         Produce text output.
    u         Use Unicode output (in the text version).
    v         Run a number of checks, and produce a report.
    x         Produce XML output.
    z         Produce ZIP file for Project Gutenberg submission (IN DEVELOPMENT).

    C=<file>  Use the given file as configuration file (default: tei2html.config).
    c=<file>  Set the custom CSS stylesheet (default: custom.css).
    i=<int>   Select the image set in kept in a directory named 'images\@<int>' (default: 0)
              (0 = not applicable; 1 = nominal 144dpi/max 720px; 2 = nominal 288dpi/max 1440px).
    l=<int>   Set the log-level (1 = Error; 2 = Warning; 3 = Info (default); 4 = Trace)
    s=<value> Set the custom option (handed to XSLT processor).
    w=<int>   Set the page width (default: 72 characters).

    adoc                            Create an AsciiDoc file.
    clean                           Clean intermediate files normally preserved.
    debug                           Debug mode.
    heatmap                         Generate a heatmap version.

    kwiclang=<languages>            Languages to be shown in KWIC, use ISO-639 codes, separated by spaces.
    kwicword=<words>                Words to be shown in KWIC, separate words by spaces.
    kwiccase=<yes/no>               Be case-sensitive in KWIC.
    kwicsort=<preceding/following>  Sort by (reverse) preceding or following context in KWIC.
    kwicmixup=<string>              Letters that can be mixed-up in KWIC, separate letters by spaces.
    kwicvariants=<number>           Report only words with at least this many variant spellings.
    kwicnocommonwords               Ignore the roughly 1000 most common words.

    notranscription                 Don't use transcription schemes.
    notranscriptionpopups           Don't use pop-ups to show Latin transcription of Greek and Cyrillic.
    pagewidth=<int>                 Set the page width (default: 72 characters).
    profile                         Profile mode.
    sql                             Generate metadata and word-lists in SQL format and attempt to store them.
    trace                           Use XSLT in trace mode.
END_OF_HELP_TEXT

if ($showHelp == 1) {
    print $helpText;
    exit(0);
}


#==============================================================================
# Configuration

my $home = $ENV{'TEI2HTML_HOME'};
my $saxonHome = $ENV{'SAXON_HOME'};
my $princeHome = $ENV{'PRINCE_HOME'};
my $mariaDBHome = $ENV{'MARIADB_HOME'};

my $isWindows = ($^O eq 'MSWin32');
my $isLinux = ($^O eq 'linux');

my $dotExe = $isWindows ? '.exe' : '';

my $LOG_LEVEL_ERROR     = 1;
my $LOG_LEVEL_WARNING   = 2;
my $LOG_LEVEL_INFO      = 3;
my $LOG_LEVEL_TRACE     = 4;

validate_environment();

my $xsldir      = abs_path($home);                                           # location of xsl stylesheets
my $toolsdir    = $home . "/tools";                                          # location of tools
my $patcdir     = $toolsdir . "/patc/transcriptions";                        # location of patc transcription files.
my $catalog     = $home . "/dtd/CATALOG";                                    # location of SGML catalog (required for nsgmls and sx)

my $javaOptions = '-Xms2048m -Xmx4096m -Xss1024k ';
my $java        = "java $javaOptions";
my $saxon       = $isWindows || $isLinux
                  ? "$java -jar " . $saxonHome . '/saxon9he.jar '
                  : 'saxon ';                                                # see http://saxon.sourceforge.net/
my $epubcheck   = "$java -jar " . $toolsdir . "/lib/epubcheck-4.0.2.jar ";   # see https://github.com/IDPF/epubcheck
my $schxslt     = "$java -jar " . $toolsdir . "/lib/schxslt-cli.jar";        # Schematron processor, see https://github.com/schxslt/schxslt
my $prince      = $princeHome . "/Engine/bin/prince" . $dotExe;              # see https://www.princexml.com/

my $schematronFile = $home . "/schematron/tei-validation.sch";               # Schematron rules
my $schematronXslt = $home . "/schematron/validation-report.xsl";            # XSLT to convert the schematron report to HTML
my $namespaceXslt  = $home . "/schematron/tei-namespace.xsl";                # XSLT to add TEI namespace to document

my $jeebies   = "jeebies";                                                   # see http://gutcheck.sourceforge.net/
my $gutcheck  = "gutcheck";
my $nsgmls    = $isWindows ? "nsgmls" : "onsgmls";                           # see http://www.jclark.com/sp/ or http://openjade.sourceforge.net/doc/index.htm
my $sx        = $isWindows ? "sx" : "osx";                                   # in the latter case, use onsgmls and osx instead of nsgmls and sx.
my $mariadb   = $mariaDBHome . "/bin/mariadb" . $dotExe;                     # on Windows: C:\Program Files\MariaDB 10.10
my $zopflipng = "zopflipng" . $dotExe;

validate_executables();
validate_files();

sub validate_executables() {
    my $path = which $zopflipng;
    if (!-x $path) {
        warning("Executable $zopflipng not found.")
    }
}

sub validate_files() {
    if (!-e $schematronFile) {
        warning("File $schematronFile not found.")
    }
}


# Dependencies between files:
#
# (Processed/)?images/*.(jpg|png) -> imageinfo.xml
# *(-[0-9].[0-9]+).tei + imageinfo.xml + tei2html.config + custom.css -> *.xml -> *-included.xml -> *-preprocessed.xml -> *.html, *.epub, readme.adoc, metadata.xml
# *(-[0-9].[0-9]+).tei -> *(-utf8).txt


if ($explicitMakeText == 0 && $makeHtml == 0 && $makePdf == 0 && $makeEpub == 0 && $makeWordlist == 0 && $makeXML == 0 && $makeKwic == 0 && $runChecks == 0 && $makeP5 == 0) {
    # Revert to old default:
    $makeText = 1;
    $makeHtml = 1;
    $makeWordlist = 1;
    $makeReadme = 1;
    $runChecks = 1;
}

if ($makeAsciiDoc == 1) {
    $makeP5 = 1;
}

if ($debug == 1 && defined $ARGV) {
    say "Called with params: $ARGV";
}

#==============================================================================


my $TMP_FILE_PREFIX = "tmp-";

my $tmpCount = 0;

# Metadata

my $pgNumber = "00000";
my $mainTitle = "";
my $shortTitle = "";
my $author = "";
my $language = "";
my $releaseDate = "";

processFiles();


sub processFiles {
    if ($inputFile eq '') {
        my ($directory) = '.';
        my @files = ();
        opendir(my $dh, $directory) or die "Cannot open directory $directory: $!";
        @files = grep (!/^\.\.?$/, readdir($dh));
        closedir($dh);

        foreach my $file (@files) {
            if ($file =~ /^([A-Za-z0-9-]*?)(-([0-9]+\.[0-9]+))?\.tei$/) {
                processFile($file);
            }
        }
    }
    else {
        processFile($inputFile);
    }
}


#
# processFile -- process a TEI file.
#
sub processFile($filename) {

    info("=== Start! =================================================================");

    my ($basename, $version, $format) = analyzeFilename($filename);

    info("Process $filename");

    if ($version >= 1.0) {
        $makeText = 0;

        # Warn about processed files missing or being out-of-date.
        if (isNewer($filename, "Processed/$basename.xml")) {
            warning("Processed/$basename.xml is missing or out-of-date!");
            $makeXML = 1;
        }
        if (isNewer($filename, "Processed/$basename.html")) {
            warning("Processed/$basename.html is missing or out-of-date!");
            $makeHtml = 1;
        }
        if (isNewer($filename, "Processed/$basename.epub")) {
            warning("Processed/$basename.epub is missing or out-of-date!");
            $makeEpub = 1;
        }
        if (isNewer($filename, $basename . "-words.html")) {
            $makeWordlist = 1;
        }
        if (isNewer($filename, "README.adoc")) {
            $makeWordlist = 1;
            $makeReadme = 1;
        }
        if (isNewer($filename, "metadata.xml")) {
            $makeMetadata = 1;
        }
    }
    if ($explicitMakeText == 1) {
        $makeText = 1;
    }

    extractMetadata($filename);
    if ($logLevel >= $LOG_LEVEL_INFO) {
        extractEntities($filename);
    }

    $atSize = determineAtSize();
    $atSize > 0 && prepareImages();
    makeQrCode($pgNumber);
    collectImageInfo();

    my $xmlFilename = $format eq 'tei' ? $basename . '.xml' : $filename;
    if ($format eq 'tei') {
        tei2xml($filename, $xmlFilename);
    }

    my $preprocessedXmlFilename = $basename . "-preprocessed.xml";
    preprocessXml($xmlFilename, $preprocessedXmlFilename);

    $runChecks    && runChecks($basename,    $filename);
    $makeWordlist && makeWordlist($basename, $preprocessedXmlFilename);
    $makeHtml     && makeHtml($basename,     $preprocessedXmlFilename);
    $makeHtml5    && makeHtml5($basename,    $preprocessedXmlFilename);
    $makeEpub     && makeEpub($basename,     $preprocessedXmlFilename);
    $makePdf      && makePdf($basename,      $preprocessedXmlFilename);
    !$runChecks && $makeKwic && makeKwic($basename, $preprocessedXmlFilename);
    $makeText     && makeText($basename,     $filename);
    $makeP5       && makeP5($basename,       $preprocessedXmlFilename);
    $makeSQL      && makeSql($preprocessedXmlFilename);
    $makeAsciiDoc && makeAsciiDoc($basename, $preprocessedXmlFilename);

    makeMetadata($preprocessedXmlFilename, $filename);
    makeReadme($preprocessedXmlFilename);

    $makePGTEI && system ("$saxon $preprocessedXmlFilename \"$xsldir/sandbox/tei2pgtei.xsl\" > $basename-pgtei.xml");

    $makeZip == 1 && $pgNumber > 0 && makeZip($basename);

    $clean && clean($basename, $version);

    info("=== Done! ==================================================================");
}


sub analyzeFilename($filename) {

    if ($filename eq "" || !($filename =~ /\.tei$/ || $filename =~ /\.xml$/)) {
        fatal("File: '$filename' doesn't look like a TEI file.");
    }

    $filename =~ /^([A-Za-z0-9-]*?)(?:-([0-9]+\.[0-9]+))?\.(tei|xml)$/;
    my $basename = $1;
    my $version = $2;
    my $format = $3;

    if ($basename eq '') {
        $filename =~ /^(.+)\.(tei|xml)$/;
        $basename = $1;
        $version = '0.0';
        $format = $2;
    }

    if (!defined $version) {
        $version = '0.0';
    }

    return ($basename, $version, $format);
}


sub clean($basename, $version) {

    trace("Remove generated files");

    removeFile("$basename-included.xml");
    removeFile("$basename-preprocessed.xml");
    removeFile("$basename.gutcheck");
    removeFile("$basename-final.gutcheck");
    removeFile("$basename.jeebies");
    removeFile("$basename-epubcheck.err");

    # removeFile("$basename-words.html");
    removeFile("$basename-checks.html");
    removeFile("$basename-$version.tei.err");
    removeFile("issues.xml");
    removeFile("metadata.sql");
    removeFile("words.sql");
}


sub trace($message) {
  if ($logLevel >= $LOG_LEVEL_TRACE) {
      print $message . "\n";
  }
}

sub info($message) {
    if ($logLevel >= $LOG_LEVEL_INFO) {
        print $message . "\n";
    }
}

sub warning($message) {
  if ($logLevel >= $LOG_LEVEL_WARNING) {
      print "WARNING: $message\n";
  }
}

sub error($message) {
  if ($logLevel >= $LOG_LEVEL_ERROR) {
      print STDERR "ERROR: $message\n";
  }
}

sub fatal($message) {
  die "FATAL: $message\n";
}

sub makeTempFile($suffix) {
    my ($fh, $filename) = tempfile(TEMPLATE => 'tmp-XXXXXXX', TMPDIR => 1, SUFFIX => $suffix);
    close $fh;
    return $filename;
}

sub removeFile($fileToRemove) {

    if (!-e $fileToRemove) {
        print "WARNING: attempt to remove non-existing file: $fileToRemove.\n";
        return;
    }

    my $fileAge = -M $fileToRemove;
    if ($fileAge > 0.0) {
        print "WARNING: attempt to remove file that pre-dates start time of script: $fileToRemove.\n";

        if ($debug == 1) {
            my $i = 1;
            print STDERR "Stack Trace:\n";
            while ( (my @call_details = (caller($i++))) ){
                print STDERR $call_details[1].":".$call_details[2]." in function ".$call_details[3]."\n";
            }
        }

        return;
    }

    my ($baseName, $directories, $suffix) = fileparse($fileToRemove);
    if ($baseName !~ /^tmp-/) {
        print "WARNING: attempt to remove file that does not start with 'tmp-': $fileToRemove.\n";

        if ($debug == 1) {
            my $i = 1;
            print STDERR "Stack Trace:\n";
            while ( (my @call_details = (caller($i++))) ){
                print STDERR $call_details[1].":".$call_details[2]." in function ".$call_details[3]."\n";
            }
        }

        return;
    }

    !$debug || print "DEBUG: Removing file: $fileToRemove.\n";
    $debug || unlink $fileToRemove;
}


sub preprocessXml($xmlFilename, $preprocessedXmlFilename)  {

    if ($force == 0 && isNewer($preprocessedXmlFilename, $xmlFilename) && isNewer($preprocessedXmlFilename, 'tei2html.config')) {
        trace("Skip conversion to preprocessed XML ($preprocessedXmlFilename newer than $xmlFilename).");
        return;
    }

    trace("Preprocess TEI file...");
    my @commands = ();
    push (@commands, "$saxon -versionmsg:off - $xsldir/include.xsl");
    push (@commands, "$saxon -versionmsg:off - $xsldir/preprocess.xsl");
    executeCommandPipeline($xmlFilename, $preprocessedXmlFilename, @commands);
}


sub makeP5($basename, $xmlFilename) {
    my $p5XmlFilename = $basename . '-p5.xml';

    if ($force == 0 && isNewer($p5XmlFilename, $xmlFilename)) {
        trace("Skip conversion to TEI P5 XML ($p5XmlFilename newer than $xmlFilename).");
        return;
    }

    trace("Convert to TEI P5 (experimental)...");
    system ("$saxon $xmlFilename $xsldir/p4top5.xsl > $p5XmlFilename");
}


sub makeMetadata($xmlFilename, $filename) {

    if ($force == 0 && isNewer('metadata.xml', $xmlFilename)) {
        trace("Skip extract metadata because 'metadata.xml' is newer than '$xmlFilename'.");
        return;
    }

    my $sha = Digest::SHA->new(256);
    $sha->addfile($filename);
    my $digest = $sha->hexdigest;
    my $digestParameter = " digest=$digest originalName=\"$filename\" ";

    trace("Extract metadata to metadata.xml...");
    system ("$saxon $digestParameter $xmlFilename $xsldir/tei2dc.xsl > metadata.xml");
}


sub makeSql($xmlFilename) {

    if ($force == 0 && isNewer('metadata.sql', $xmlFilename)) {
        trace("Skip create metadata in SQL because 'metadata.sql' is newer than '$xmlFilename'.");
        return;
    }

    trace("Extract metadata to metadata.sql...");
    system ("$saxon $xmlFilename $xsldir/tei2sql.xsl > metadata.sql");

    if ($pgNumber > 0 && -e "metadata.sql") {
        trace("Store metadata in words database");
        system ("$mariadb -D words < metadata.sql");
    }
}


sub makeReadme($xmlFilename) {

    if ($force == 0 && isNewer('README.adoc', $xmlFilename)) {
        trace("Skip create readme because 'README.adoc' is newer than '$xmlFilename'.");
        return;
    }

    my $imageDir = 'images';
    if (-d 'Processed/images@1') {
        $imageDir = 'images@1';
    }
    my $imageDirParameter = "imageDir=\"$imageDir\"";

    my $usageFileParameter = "";
    if (-e "usage.xml") {
        $usageFileParameter = "usageFile=\"usage.xml\"";
    }

    trace("Extract metadata to README.adoc...");
    system ("$saxon $xmlFilename $xsldir/tei2adoc.xsl $imageDirParameter $usageFileParameter > README.adoc");
}


sub makeKwic($basename, $xmlFilename) {

    my $kwicFilename = determineKwicFilename($basename);

    if ($force == 0 && isNewer($kwicFilename, $xmlFilename)) {
        trace("Skip creation of KWIC ($kwicFilename newer than $xmlFilename).");
        return;
    }

    my $saxonParameters = determineSaxonParameters();

    my $kwicLanguagesParameter = ($kwicLanguages eq '') ? '' : "select-language=\"$kwicLanguages\"";
    my $kwicKeywordParameter = ($kwicWords eq '') ? '' : "keyword=\"$kwicWords\"";
    my $kwicSortParameter = ($kwicSort eq '') ? '' : "sort-context=\"$kwicSort\"";
    my $kwicMixupParameter = ($kwicMixup eq '') ? '' : "mixup=\"$kwicMixup\"";
    my $kwicCaseSensitiveParameter = ($kwicCaseSensitive eq 'yes' or $kwicCaseSensitive eq 'true') ? 'case-sensitive=true' : '';
    my $kwicVariantsParameter = ($kwicVariants > 1) ? "min-variant-count=\"$kwicVariants\"" : '';
    my $kwicNoCommonWordsParameter = ($kwicNoCommonWords == 1) ? "no-common-words=true" : '';

    trace("Generate a KWIC index (this may take some time)...");
    system ("$saxon $xmlFilename $xsldir/xml2kwic.xsl $saxonParameters $kwicLanguagesParameter $kwicSortParameter $kwicKeywordParameter $kwicMixupParameter $kwicCaseSensitiveParameter $kwicVariantsParameter $kwicNoCommonWordsParameter > $kwicFilename");
}


sub determineKwicFilename($basename) {

    my $namePartLanguage = $kwicLanguages;
    $namePartLanguage =~ tr/ /-/;
    if ($namePartLanguage ne '') {
        $namePartLanguage = '-' . $namePartLanguage;
    }

    my $namePartWord = $kwicWords;
    $namePartWord =~ tr/ /-/;
    if ($namePartWord ne '') {
        $namePartWord = '-' . $namePartWord;
    }

    my $namePartMixup = $kwicMixup;
    $namePartMixup =~ tr/ /-/;
    if ($namePartMixup ne '') {
        $namePartMixup = '-mixup-' . $namePartMixup;
    }

    my $namePartVariants = '';
    if ($kwicVariants > 1) {
        $namePartVariants = '-variants-' . $kwicVariants;
    }

    return $basename . '-kwic' . $namePartLanguage . $namePartWord . $namePartMixup . $namePartVariants . '.html';
}


sub makeQrCode($number) {

    if ($number > 0) {
        my $imageDir = '.';
        if (-d 'images') {
            $imageDir = 'images';
        } elsif (-d 'Processed/images') {
            $imageDir = 'Processed/images';
        }

        if ($atSize > 0) {
            makeQrCodeAtSize($number, $imageDir, $atSize * 4);
        }

        if (-d 'Processed/images@1') {
            makeQrCodeAtSize($number, 'Processed/images@1', 4);
        }

        if (-d 'Processed/images@2') {
            makeQrCodeAtSize($number, 'Processed/images@2', 8);
        }
    }
}


sub makeQrCodeAtSize($number, $imageDir, $scale) {
    my $file = $imageDir . '/qr' . $number . '.png';
    if (not -e $file) {
        # Generate a QR code with a transparent background.
        my $tmpFile = makeTempFile('.png');

        system('qrencode', '-s', $scale, '-m', '1', '-o', $tmpFile, '--background=ffffff00', '--foreground=000000', "https://www.gutenberg.org/ebooks/$number");

        # Optimize the generated QR code.
        system ($zopflipng, '-m', $tmpFile, $file);
        removeFile($tmpFile);
    }
}

sub gutenberg_isbn13($ebook_number) {
    my $prefix = '979-8-238-';
    my $number = sprintf("%05d", int($ebook_number));
    my $isbn12 = $prefix . $number;
    return $isbn12 . '-' . isbn13_checksum($isbn12);
}

sub isbn13_checksum($isbn12) {
    my $clean = $isbn12;
    $clean =~ s/[^0-9]//g;

    my $total = 0;
    for my $i (0 .. 11) {
        my $digit = substr($clean, $i, 1);
        my $weight = ($i % 2 == 1) ? 3 : 1;
        $total += $digit * $weight;
    }
    return scalar(($10 - ($total % 10)) % 10);
}

sub makeHtml($basename, $xmlFile) {
    my $htmlFile = $basename . '.html';
    makeHtmlCommon($basename, $xmlFile, $htmlFile, "tei2html.xsl");
}


sub makeHtml5($basename, $xmlFile) {
    my $htmlFile = $basename . '-h5.html';
    makeHtmlCommon($basename, $xmlFile, $htmlFile, "tei2html5.xsl");
}


sub makeHtmlCommon($basename, $xmlFile, $htmlFile, $xsltFile) {
    if ($force == 0 && isNewer($htmlFile, $xmlFile)) {
        trace("Skip conversion to HTML ($htmlFile newer than $xmlFile).");
        return;
    }

    my $saxonParameters = determineSaxonParameters();
    trace("Create HTML version...");
    my @commands = ();
    push (@commands, "$saxon - $xsldir/$xsltFile $saxonParameters basename=\"$basename\"");
    push (@commands, "perl $toolsdir/wipeids.pl");
    if ($useTidy != 0) {
        push (@commands, "tidy -wrap $pageWidth -f $basename-tidy.err ")
    } else {
        push (@commands, "perl $toolsdir/cleanHtml.pl");
    }
    if (getBooleanSetting('pg.compliant')) {
        warn("Stripping modern CSS from HTML");
        push (@commands, "perl $toolsdir/resolve-css-vars.pl");
    }
    
    executeCommandPipeline($xmlFile, $htmlFile, @commands);
}


sub makePdf($basename, $xmlFile) {
    my $pdfFile =  $basename . '.pdf';

    if ($force == 0 && isNewer($pdfFile, $xmlFile)) {
        trace("Skip conversion to PDF ($pdfFile newer than $xmlFile).");
        return;
    }

    my $tmpFile1 = makeTempFile('.html');
    my $tmpFile2 = makeTempFile('.html');

    my $saxonParameters = determineSaxonParameters();

    # Do the HTML transform again, but with an additional parameter to apply Prince specific rules in the XSLT transform.
    trace("Create PDF version...");
    system ("$saxon $xmlFile $xsldir/tei2html.xsl $saxonParameters optionPrinceMarkup=\"Yes\" > $tmpFile1");
    system ("perl $toolsdir/wipeids.pl $tmpFile1 > $tmpFile2");
    system ("sed \"s/^[ \t]*//g\" < $tmpFile2 > $basename-prince.html");
    system ("$prince $basename-prince.html $pdfFile");

    removeFile($tmpFile1);
    removeFile($tmpFile2);
}


sub makeEpub($basename, $xmlFile) {
    my $epubFile = $basename . '.epub';

    if ($force == 0 && isNewer($epubFile, $xmlFile)) {
        trace("Skip conversion to ePub ($epubFile newer than $xmlFile).");
        return;
    }

    my $tmpFile = makeTempFile('.html');

    my $saxonParameters = determineSaxonParameters();
    trace("Create ePub version from $xmlFile...");
    mkdir('epub');
    copyImages('epub/images');
    # copyFormulas('epub/formulas'); # Not including formulas in ePub, as they are embedded as MathML (TODO: this is default, handle non-default situations)
    copyAudio('epub/audio');
    copyMusic('epub/music');
    copyFonts('epub/fonts');

    system ("$saxon $xmlFile $xsldir/tei2epub.xsl $saxonParameters basename=\"$basename\" epubversion=\"$epubVersion\" > $tmpFile");
    
    # remove modern CSS from the generated CSS file.
    my $tmpCSS = makeTempFile('.css');
    system ("perl -S resolve-css-vars.pl \"epub/$basename.css\" > $tmpCSS");
    move($tmpCSS, "epub/$basename.css") or die "Move failed: $!";

    removeFile($epubFile);
    chdir 'epub';
    system ("zip -Xr9Dq ../$epubFile mimetype");
    system ("zip -Xr9Dq ../$epubFile * -x mimetype");
    chdir '..';

    system ("$epubcheck $epubFile 2> $basename-epubcheck.err");

    removeFile($tmpFile);
    $debug || remove_tree('epub');
}


sub makeText($basename, $filename) {
    my $textFile = $basename . ($useUnicode == 1 ? '-utf8' : '') . '.txt';

    if ($force == 0 && isNewer($textFile, $filename)) {
        trace("Skip conversion to text file ($textFile newer than $filename).");
        return;
    }

    trace("Create text version from $filename...");

    my $transcribedFile = makeTempFile('.txt');
    if ($useUnicode == 1) {
        transcribe($filename, $transcribedFile, 1);
    } else {
        copy($filename, $transcribedFile);
    }

    my $concatNotesFile = makeTempFile('.txt');
    system ("perl $toolsdir/extractNotes.pl $transcribedFile > $concatNotesFile");
    removeFile($transcribedFile);

    my $options = '';
    $options .= $useUnicode == 1 ? ' -u ' : '';
    $options .= $logLevel > 3 ? ' -v ' : '';
    $options .= $txtBorderStyle != 0 ? " --borderstyle=$txtBorderStyle " : '';
    $options .= $txtUseItalics != 0 ? " --useitalics=$txtUseItalics " : '';
    $options .= $txtCenterTables != 0 ? " --centertables=$txtCenterTables " : '';
    $options .= " -w $pageWidth ";

    my $stripTagsFile = makeTempFile('.txt');
    system ("perl $toolsdir/tei2txt.pl " . $options . " $concatNotesFile > $stripTagsFile");
    removeFile($concatNotesFile);

    if ($useUnicode == 1) {
        # Use our own script to wrap lines, as fmt cannot deal with unicode text.
        # system ("perl -S wraplines.pl $stripTagsFile > $textFile");
        system ("perl -S wrapLinesUnicode.pl -w=$pageWidth $stripTagsFile > $textFile");
    } else {
        # system ("perl -S wraplines.pl $stripTagsFile > $basename.txt");
        system ("fmt -sw$pageWidth $stripTagsFile > $textFile");
    }
    removeFile($stripTagsFile);

    system ("$gutcheck $textFile > $basename.gutcheck");
    system ("$jeebies $textFile > $basename.jeebies");

    # Check the version in the Processed directory as well.
    if (-f "Processed/$textFile") {
        system ("$gutcheck Processed/$textFile > $basename-final.gutcheck");
    }

    # check for required manual interventions
    my $containsError = system ("grep -q \"\\[ERROR:\" $textFile");
    if ($containsError == 0) {
        warning("Please check $textFile for [ERROR: ...] messages.");
    }
    my $containsTable = system ("grep -q \"TABLE\" $textFile");
    if ($containsTable == 0) {
        warning("Please check $textFile for TABLEs.");
    }
    my $containsFigure = system ("grep -q \"FIGURE\" $textFile");
    if ($containsFigure == 0) {
        warning("Please check $textFile for FIGUREs.");
    }
}


sub makeWordlist($basename, $xmlFile) {
    my $wordlistFile = $basename . '-words.html';

    if ($force == 0 && isNewer($wordlistFile, $xmlFile)) {
        trace("Skip creation of word list ($wordlistFile newer than $xmlFile).");
        return;
    }

    my $tmpFile = makeTempFile('.html');

    my $options = $debug ? ' -v ' : '';
    $options .= $makeHeatMap ? ' -m ' : '';
    $options .= $makeSQL ? ' -s ' : '';

    trace("Report on word usage...");
    system ("perl $toolsdir/ucwords.pl -x $options $xmlFile > $tmpFile");
    system ("perl $toolsdir/ent2ucs.pl $tmpFile > $wordlistFile");

    removeFile($tmpFile);

    if ($pgNumber > 0 && -e "words.sql") {
        trace("Store word usage in words database");
        system ("$mariadb -D words < words.sql");
    }

    # Create a text heat map.
    if (-f 'heatmap.xml') {
        trace("Create text heat map...");
        system ("$saxon heatmap.xml $xsldir/tei2html.xsl customCssFile=\"file:$xsldir/style/heatmap.css\" > heatmap.html");
    }
}


sub determineSaxonParameters {
    my $pwd = getcwd();
    $pwd =~ s/\\/\//g;

    # Since the XSLT processor cannot find files easily, we have to provide the imageinfo file with a full path as a parameter.
    my $fileImageParam = '';
    if (-f 'imageinfo.xml') {
        $fileImageParam = "imageInfoFile=\"file:/$pwd/imageinfo.xml\"";
    }

    # Since the XSLT processor cannot find files easily, we have to provide the custom CSS file with a full path in a parameter.
    my $cssFileParam = '';
    if (-f $customStylesheet || -f $customStylesheet . '.xml') {
        trace("Add custom stylesheet: $customStylesheet ...");
        $cssFileParam = "customCssFile=\"file:/$pwd/$customStylesheet\"";
    }

    my $configurationFileParam = '';
    if (-f $configurationFile) {
        trace("Add custom configuration: $configurationFile ...");
        $configurationFileParam = "configurationFile=\"file:/$pwd/$configurationFile\"";
    }

    my $opfManifestFileParam = '';
    if (-f 'opf-manifest.xml') {
        trace("Add additional elements for the OPF manifest...");
        $opfManifestFileParam = "opfManifestFile=\"file:/$pwd/opf-manifest.xml\"";
    }

    my $opfMetadataFileParam = '';
    if (-f 'opf-metadata.xml') {
        trace("Add additional items to the OPF metadata...");
        $opfMetadataFileParam = "opfMetadataFile=\"file:/$pwd/opf-metadata.xml\"";
    }

    my $traceArguments = '';
    if ($trace == 1) {
        $traceArguments = ' -T -traceout:trace.txt ';
    }

    my $profileArguments = '';
    if ($profile == 1) {
        $profileArguments = ' -TP:profile.html ';
    }

    return "$traceArguments $profileArguments $customOption $fileImageParam $cssFileParam $configurationFileParam $opfManifestFileParam $opfMetadataFileParam ";
}


#
# makeZip -- Prepare a zip file for (re-)submission to Project Gutenberg.
#
sub makeZip($basename) {

    trace("Prepare a zip file for (re-)submission to Project Gutenberg");

    if (!-f $pgNumber) {
        mkdir $pgNumber;
    }

    if (!-d $pgNumber) {
        error("Failed to create directory $pgNumber, will not make zip file.");
        return;
    }

    # Copy text version to final location

    my $textFilename = 'Processed/' . $basename . '.txt';

    if (-f $textFilename) {
        copy($textFilename, $pgNumber . '/' . $pgNumber . '.txt');

        # TODO: append PG header and footer.
    }

    # Copy HTML version to final location
    if (-f $basename . '.html') {
        my $htmlDirectory = $pgNumber . '/' . $pgNumber . '-h';
        if (!-f $htmlDirectory) {
            mkdir $htmlDirectory;
        }
        copy($basename . '.html', $htmlDirectory . '/' . $pgNumber . '.html');

        # TODO: append PG header and footer.

        copyImages("$htmlDirectory/images");
    }

    # Zip the whole structure.
    system ("zip -Xr9Dq $pgNumber.zip $pgNumber");
}


#
# extractMetadata -- try to extract some metadata from an SGML TEI file.
#
sub extractMetadata($file) {

    open my $fileHandle, '<', $file or fatal("Could not open '$file' to extract metadata: $!");

    # Skip upto start of actual text.
    while (<$fileHandle>) {
        my $line = $_;
        if ($line =~ /<TEI.2 lang=\"?([a-z][a-z]).*?\"?>/) {
            $language = $1;
        }
        if ($line =~ /<idno type=\"?PGnum\"?>([0-9]+)<\/idno>/) {
            $pgNumber = $1;
        }
        if ($line =~ /<author\b.*?>(.*?)<\/author>/) {
            if ($author eq '') {
                $author = $1;
            } else {
                $author .= ', ' . $1;
            }
        }
        if ($line =~ /<date\b.*?>(.*?)<\/date>/) {
            $releaseDate = $1;
        }
        if ($line =~ /<title(?: nfc=\"?[0-9]+\"?)?>(.*?)<\/title>/) {
            $mainTitle = $1;
        }
        if ($line =~ /<title type=\"?short\"?(?: nfc=\"?[0-9]+\"?)?>(.*?)<\/title>/) {
            $shortTitle = $1;
        }
        if ($line =~ /<title type=\"?pgshort\"?>(.*?)<\/title>/) {
            $shortTitle = $1;
        }

        # All relevant metadata should be in or before the publicationStmt.
        if ($line =~ /<\/publicationStmt>/) {
            last;
        }
    }
    close($fileHandle);

    if (length($mainTitle) > 26 && $shortTitle eq '') {
        warning("Long title longer than 26 characters, but no short title given");
    }

    if (length($mainTitle) <= 26 && $shortTitle eq '') {
        $shortTitle = $mainTitle;
    }

    if (length($shortTitle) > 26 ) {
        warning("Short title too long (should be less than 27 characters)");
    }

    info("----------------------------------------------------------------------------");
    info("Author:       $author");
    info("Title:        $mainTitle");
    info("Short title:  $shortTitle");
    info("Language:     $language");
    info("Ebook #:      $pgNumber");
    info("Release Date: $releaseDate");
    info("----------------------------------------------------------------------------");
}


#
# extractEntities -- Extract a list of entities used.
#
sub extractEntities($file) {
    my %entityHash = ();
    my $entityPattern = "\&([a-z0-9._-]+);";

    open my $fileHandle, '<', $file or fatal("Could not open '$file': $!");

    while (<$fileHandle>) {
        my $remainder = $_;
        while ($remainder =~ /$entityPattern/i) {
            $remainder = $';
            my $entity = $1;
            $entityHash{$entity}++;
        }
    }
    close $fileHandle;

    delete @entityHash{ qw(lt gt amp quot availability.en availability.nl) };

    # Report found entities:
    if (keys %entityHash > 0) {
        print "<!DOCTYPE TEI.2 PUBLIC \"-//TEI//DTD TEI Lite 1.0//EN\" [\n\n";
        my @entityList = sort keys %entityHash;
        my $maxEntityLength = 1 + length longestString(@entityList);
        my @translationList = map { utf2numericEntities(translateEntity($_)) } @entityList;
        my $maxTranslationLength = 1 + length longestString(@translationList);

        foreach my $entity (@entityList) {
            my $translation = utf2numericEntities(translateEntity($entity));
            my $paddedEntity = sprintf "%s%-*s", $entity, $maxEntityLength - length $entity, ' ';
            my $paddedTranslation = sprintf "\"%s\"%-*s", $translation, $maxTranslationLength - length $translation, ' ';
            my $count = $entityHash{$entity};
            my $paddedCount = sprintf "%-*s %s", 6 - length $count, ' ', $count;
            print "    <!ENTITY $paddedEntity CDATA $paddedTranslation -- $paddedCount -->\n";
        }
        print "\n]>\n\n";
    }
}


sub longestString {
    my $max = -1;
    my $max_ref;
    for (@_) {
        if (length > $max) {
            $max = length;
            $max_ref = \$_;
        }
    }
    $$max_ref;
}


#
# runChecks -- run various checks on the file. To help error reporting, line/column information is
# added to the TEI file first.
#
sub runChecks($basename, $filename) {
    $filename =~ /^(.*)\.(xml|tei)$/;
    my $format = $2;
    my $checkFilename = $basename . '-checks.html';

    if ($force == 0 && isNewer($checkFilename, $filename)) {
        trace("Skip run checks because '$checkFilename' is newer than '$filename'.");
        return;
    }
    trace("Run checks on $filename.");

    my @commands = convertNotationsCommands($filename, $format);
    push (@commands, transcribeCommands($filename, 1));
    push (@commands, "perl $toolsdir/addPositionInfo.pl");

    my $positionInfoFilename = makeTempFile(".$format");

    executeCommandPipeline($filename, $positionInfoFilename, @commands);

    if ($format eq 'tei') {
        my $tmpFile = makeTempFile('.tei');

        # Hide a number of entities for the checks, so matching pairs of punctuation can be
        # verified. The trick used is that unmatched parentheses and brackets can be represented
        # by their SGML entities, and those entities will be mapped to alternative characters
        # for the test only. Similarly, the &apos; entity is mapped to &mlapos;, instead of &rsquo;.
        system ("perl $toolsdir/precheck.pl \"$positionInfoFilename\" > \"$tmpFile\"");
        removeFile($positionInfoFilename);

        tei2xml($tmpFile, $positionInfoFilename);
        removeFile($tmpFile);
        removeFile($tmpFile . '.err');
    }

    my $xmlFilename = makeTempFile('.xml');

    system ("$saxon \"$positionInfoFilename\" $xsldir/preprocess.xsl > $xmlFilename");

    system ("$saxon \"$xmlFilename\" $xsldir/checks.xsl " . determineSaxonParameters() . " > \"$checkFilename\"");

    runSchematron($basename, $xmlFilename);

    $makeKwic && makeKwic($basename, $xmlFilename);

    removeFile($positionInfoFilename);
    removeFile($xmlFilename);
}


sub runSchematron($basename, $xmlFilename) {

    ## The schematron wants the document to be in the TEI namespace: "http://www.tei-c.org/ns/1.0"
    my $namespacedXmlFile = makeTempFile('.xml');
    system("$saxon -s:$xmlFilename -xsl:$namespaceXslt -o:$namespacedXmlFile");

    my $schematronXmlReportFile = makeTempFile('.xml');
    trace("Run schematron checks: $schxslt -s $schematronFile -d $namespacedXmlFile -o $schematronXmlReportFile");
    my $result = system("$schxslt -s $schematronFile -d $namespacedXmlFile -o $schematronXmlReportFile");

    if ($result != 0) {
        warning("Schematron validation failed!");
    }

    trace("Transform schematron result to HTML: $saxon -s:$schematronXmlReportFile -xsl:$schematronXslt -o:$basename-schematron-report.html");
    my $transform_result = system("$saxon -s:$schematronXmlReportFile -xsl:$schematronXslt -o:$basename-schematron-report.html");

    removeFile($namespacedXmlFile);
    removeFile($schematronXmlReportFile);
}


sub makeAsciiDoc($basename, $xmlFilename) {
    my $xmlP5FileName = $basename . '-p5.xml';

    ## tei2asciidoc.xsl wants the document to be in the TEI namespace: "http://www.tei-c.org/ns/1.0"
    my $namespacedXmlFile = makeTempFile('.xml');
    system("$saxon -s:$xmlP5FileName -xsl:$namespaceXslt -o:$namespacedXmlFile");

    trace("Convert to AsciiDoc: $saxon -s:$namespacedXmlFile -xsl:$xsldir/tei2asciidoc.xsl -o:$basename.adoc");
    my $transform_result = system("$saxon -s:$namespacedXmlFile -xsl:$xsldir/tei2asciidoc.xsl -o:$basename.adoc");

    removeFile($namespacedXmlFile);
}


#
# isNewer -- determine whether the derived file exists, is not empty, and is newer than the source file
#
sub isNewer($sourceFile, $derivedFile) {
    my $sourceTimestamp = -e $sourceFile ? (stat($sourceFile)->mtime) : 0;
    my $derivedTimestamp = -e $derivedFile ? (stat($derivedFile)->mtime) : 0;
    my $isNewer = $sourceTimestamp > $derivedTimestamp ? 1 : 0;
    return $isNewer;
}


#
# collectImageInfo -- collect information about images in the imageinfo.xml file.
#
sub collectImageInfo {
    if (-d 'images') {
        trace("Collect image dimensions from 'images'...");
        system ("perl $toolsdir/imageinfo.pl images > imageinfo.xml");
    } elsif (-d 'Processed') {
        trace("Collect image dimensions from 'Processed/images'...");
        system ("perl $toolsdir/imageinfo.pl -d=1 Processed > imageinfo.xml");
    }

    if (-d 'music') {
        trace("Collect information from 'music'...");
        system ("perl $toolsdir/imageinfo.pl music > musicinfo.xml");
    } elsif (-d 'Processed/music') {
        trace("Collect information from 'Processed/music'...");
        system ("perl $toolsdir/imageinfo.pl -d=1 Processed/music > musicinfo.xml");
    }
}


#
# determineAtSize -- read the scale factor from tei2html.config.
#
sub determineAtSize {
    my $scale = getSetting('images.scale', 1);
    return round(1.0/$scale);
}


#
# getSetting -- read a value from tei2html.config.
#
sub getSetting($name, $default) {
    if (!-e 'tei2html.config') {
        return $default;
    }

    my $value = '';

    # Use eval, so we can recover from fatal parse errors in XML:XPath.
    eval {
        my $xpath = XML::XPath->new(filename => 'tei2html.config');
        my $node = $xpath->find("/tei2html.config/$name");
        $value = $node->string_value();
        $xpath->cleanup();
        1;
    } or do {
        error("Problem parsing tei2html.config.");
    };
    if ($value eq '') {
        $value = $default;
    }
    return $value;
}

sub getBooleanSetting($name) {
    my $setting = getSetting($name, 'false');
    return lc($setting) eq 'true' || lc($setting) eq 'yes';
}


#
# prepareImages -- copy images in the selected resolution ('@-size') to the main images directory
#
sub prepareImages {
    my $source = 'Processed/images@' . $atSize;
    my $destination = 'Processed/images';

    if (!-d $source) {
        warning("Source directory $source does not exist");
        return;
    }

    if (-d $destination) {
        # Destination exists, prevent copying into it.
        warning("Destination '$destination' exists; will not copy images again");
        return;
    }

    dircopy($source, $destination) or die "dircopy failed: $!";
}


#
# copyImages -- copy image files for use in ePub.
#
sub copyImages($destination) {

    if (-d $destination) {
        # Destination exists, prevent copying into it.
        warning("Destination exists; will not copy images again");
        return;
    }

    if (-d 'images') {
        dircopy('image', $destination) or die "dircopy failed: $!";
    } elsif (-d 'Processed/images') {
        dircopy('Processed/images', $destination) or die "dircopy failed: $!";
    }
}


#
# copyFormulas -- copy formula svg-files for use in ePub.
#
sub copyFormulas($destination) {
    if (-d 'formulas') {
        dircopy('formulas', $destination) or die "dircopy failed: $!";
    } elsif (-d 'Processed/formulas') {
        dircopy('Processed/formulas', $destination) or die "dircopy failed: $!";
    }
}

#
# copyAudio -- copy audio files for use in ePub.
#
sub copyAudio($destination) {
    if (-d 'audio') {
        dircopy('audio', $destination) or die "dircopy failed: $!";
    } elsif (-d 'Processed/audio') {
        dircopy('Processed/audio', $destination) or die "dircopy failed: $!";
    }
}

sub copyMusic($destination) {
    if (-d 'music') {
        dircopy('music', $destination) or die "dircopy failed: $!";
    } elsif (-d 'Processed/music') {
        dircopy('Processed/music', $destination) or die "dircopy failed: $!";
    }
}


#
# copyFonts -- copy fonts files for use in ePub.
#
sub copyFonts($destination) {
    if (-d 'fonts') {
        dircopy('fonts', $destination) or die "dircopy failed: $!";
    } elsif (-d 'Processed/fonts') {
        dircopy('Processed/fonts', $destination) or die "dircopy failed: $!";
    }
}


#
# tei2xml -- convert a file from SGML TEI to XML, also convert various ad-hoc notations if needed.
#
sub tei2xml($sgmlFile, $xmlFile) {

    if ($force == 0 && isNewer($xmlFile, $sgmlFile)) {
        trace("Skip conversion to XML ('$xmlFile' newer than '$sgmlFile').");
        return;
    }

    trace("Convert SGML file '$sgmlFile' to XML file '$xmlFile'.");

    my $notationFile = makeTempFile('.tei');
    convertNotations($sgmlFile, $notationFile, 'tei');

    my $transcribedFile = makeTempFile('.tei');
    transcribe($notationFile, $transcribedFile, $noTranscriptionPopups);

    checkSgml($transcribedFile, $sgmlFile);
    convertSgmlToXml($transcribedFile, $xmlFile);

    removeFile($notationFile);
    removeFile($transcribedFile);
}

#
# checkSgml -- validate the TEI SGML against the DTD and filter reported issues.
#
sub checkSgml($inFile, $sgmlFile) {

    my $nsgmlFile = makeTempFile('.nsgml');
    my $sgmlErrorFile = makeTempFile('.err');

    trace("Check SGML...");
    my $nsgmlResult = system ("$nsgmls -c \"$catalog\" -wall -E100000 -g -f $sgmlErrorFile $inFile > $nsgmlFile");
    if ($nsgmlResult != 0) {
        warning("$nsgmls found validation errors in $sgmlFile.");
    }
    removeFile($nsgmlFile);
    system ("perl $toolsdir/filter-nsgmls-errors.pl $sgmlErrorFile > $sgmlFile.err");
    system ("cat $sgmlFile.err");
    removeFile($sgmlErrorFile);
}

#
# convertSgmlToXml -- pipeline to convert TEI SGML to XML. This first hides any entities
# present using an ad-hoc notation, then calls sx to do the actual conversion, then
# applies a XSLT stylesheet to correct the case of elements, and finally restores
# entities and converts the resulting file to Unicode.
#
sub convertSgmlToXml($inFile, $outFile) {

    trace("Convert SGML to XML...");

    my $sxErrorFile = makeTempFile('.err');

    my @commands = ();
    push (@commands, "sed \"s/\\&/|xxxx|/g\"");
    push (@commands, "$sx -c \"$catalog\" -E100000 -xlower -xcomment -xempty -xndata -f $sxErrorFile");
    push (@commands, "$saxon -versionmsg:off - $xsldir/tei2tei.xsl");
    push (@commands, "sed \"s/|xxxx|/\\&/g\"");
    push (@commands, "perl $toolsdir/ent2ucs.pl");

    executeCommandPipeline($inFile, $outFile, @commands);
    removeFile($sxErrorFile);
}


sub convertNotations($inFile, $outFile, $format) {
    my @commands = convertNotationsCommands($inFile, $format);
    executeCommandPipeline($inFile, $outFile, @commands);
}


sub convertNotationsCommands($inFile, $format) {
    my @commands = ();

    $format eq 'tei' && push (@commands, "patc -p $toolsdir/patc/win2sgml.pat");

    if ($noTranscription == 0) {
        containsTag($inFile, '<INTRA')      and push (@commands, "perl $toolsdir/intralinear.pl");
        containsTag($inFile, '[DRAUGHTS]')  and push (@commands, "perl $toolsdir/convertDraughtsDiagram.pl");
        containsTag($inFile, '[crossword]') and push (@commands, "perl $toolsdir/convertCrossWord.pl");
    }
    return @commands;
}


sub executeCommandPipeline($inFile, $outFile, @commands) {

    unshift (@commands, "cat $inFile");
    push (@commands, "cat >$outFile");

    my $command = join (" | ", @commands);
    trace("Executing command pipeline:\n$command");
    system ($command);
}


#
# transcribe -- transcribe foreign scripts in special notations to entities.
#
sub transcribe($inFile, $outFile, $noPopups) {
    my @commands = transcribeCommands($inFile, $noPopups);
    executeCommandPipeline($inFile, $outFile, @commands);
}


sub transcribeCommands($inFile, $noPopups) {
    my @commands = ();

    if ($noTranscription == 0) {
        my $containsGreek = containsGreek($inFile);
        my $containsCyrillic = containsCyrillic($inFile);
        my $containsSerbian = containsTag($inFile, '<SR>');

        if ($noPopups == 0 and needsTranscriptionPopups($inFile)) {
            push (@commands, "perl $toolsdir/addTrans.pl -x");
            $containsGreek      and push (@commands, "patc -p $patcdir/greek/grt2sgml.pat");
            $containsCyrillic   and push (@commands, "patc -p $patcdir/cyrillic/cyt2sgml.pat");
            $containsSerbian    and push (@commands, "patc -p $patcdir/cyrillic/srt2sgml.pat");
        }

        $containsGreek               and push (@commands, "patc -p $patcdir/greek/gr2sgml.pat");       # Greek; Classical Greek; Tosk (Southern Albanian)
        $containsCyrillic            and push (@commands, "patc -p $patcdir/cyrillic/cy2sgml.pat");    # Russian; Ukrainian
        $containsSerbian             and push (@commands, "patc -p $patcdir/cyrillic/sr2sgml.pat");    # Serbian
        containsTag($inFile, '<HE>') and push (@commands, "patc -p $patcdir/hebrew/he2sgml.pat");      # Hebrew
        containsTag($inFile, '<AR>') and push (@commands, "patc -p $patcdir/arabic/ar2sgml.pat");      # Arabic
        containsTag($inFile, '<AS>') and push (@commands, "patc -p $patcdir/indic/as2ucs.pat");        # Assamese
        containsTag($inFile, '<BN>') and push (@commands, "patc -p $patcdir/indic/bn2ucs.pat");        # Bengali
        containsTag($inFile, '<TL>') and push (@commands, "patc -p $patcdir/tagalog/tagalog.pat");     # Tagalog (Baybayin)
        containsTag($inFile, '<TA>') and push (@commands, "patc -p $patcdir/indic/ta2ucs.pat");        # Tamil
        containsTag($inFile, '<SY>') and push (@commands, "patc -p $patcdir/syriac/sy2sgml.pat");      # Syriac
        containsTag($inFile, '<CO>') and push (@commands, "patc -p $patcdir/coptic/co2sgml.pat");      # Coptic
        containsTag($inFile, '<HG>') and push (@commands, "patc -p $patcdir/hieroglyphs/hg2sgml.pat"); # Hieroglyphs
        containsDevanagari($inFile)  and push (@commands, "patc -p $patcdir/indic/dn2ucs.pat");        # Sanskrit (Devanagari); Hindi (Devanagari)
        containsNastaliq($inFile)    and push (@commands, "patc -p $patcdir/arabic/ur2sgml.pat");      # Urdu; Farsi

        my $debugOption = $debug ? ' -d ' : '';
        containsTag($inFile, '<BO>') and push (@commands, "perl $toolsdir/convertWylie.pl $debugOption"); # Tibetan
    }
    return @commands;
}


sub containsTag($file, $tag) {
    open my $fh, '<', $file or die "Cannot open '$file': $!";
    while (<$fh>) {
        return 1 if index($_, $tag) >= 0;
    }
    return 0;
}

sub containsPattern($file, $pattern) {
    open my $fh, '<', $file or die "Cannot open '$file': $!";
    while (<$fh>) {
        return 1 if /$pattern/;
    }
    return 0;
}

sub containsGreek($file) {
    return containsPattern($file, '<EL>|<GR>|<ALS>');
}

sub containsCyrillic {
    my $file = shift;
    return containsPattern($file, '<CY>|<RU>|<UK>|<RUX>');
}

sub containsDevanagari($file) {
    return containsPattern($file, '<SA>|<HI>');
}

sub containsNastaliq($file) {
    return containsPattern($file, '<UR>|<FA>');
}

sub needsTranscriptionPopups($file) {
    return containsPattern($file, '<EL>|<GR>|<ALS>|<CY>|<RU>|<UK>|<RUX>|<SR>');
}


sub validate_environment() {
    if (!defined $home) {
        die "Environment variable 'TEI2HTML_HOME' not set.";
    }
    if (!-d $home) {
        die "Directory $home does not exist.";
    }

    if (!defined $saxonHome) {
        die "Environment variable 'SAXON_HOME' not set.";
    }
    if (!-d $saxonHome) {
        warning("Directory $saxonHome does not exist.");
    }

    if (!defined $princeHome) {
        warning("Environment variable 'PRINCE_HOME' not set.");
    } else {
        if (!-d $princeHome) {
            die "Directory $princeHome does not exist.";
        }
    }

    if (!defined $mariaDBHome) {
        warning("Environment variable 'PRINCE_HOME' not set.");
    } else {
        if (!-d $mariaDBHome) {
            die "Directory $mariaDBHome does not exist.";
        }
    }
}