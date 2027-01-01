# Todos

## General

- [ ] Set up notification emails.  Doesn't work for toolforge-jobs (<https://wikitech.wikimedia.org/wiki/Help:Toolforge/Email#Sending_via_the_command_line>), and since `onfinish` does it no matter what, then maybe consider <https://metacpan.org/dist/Log-Log4perl/view/lib/Log/Log4perl/FAQ.pm#How-can-I-configure-Log::Log4perl-to-send-me-email-if-something-happens?> if necessary.  See also <https://metacpan.org/pod/Email::Simple> and <https://perldoc.perl.org/5.39.4/perlfaq9#How-do-I-send-email?>.  Old examples in past commits.  Maybe custom appender is the way to go, but implies config file.   Can just do via other modules.
  - <https://metacpan.org/pod/Log::Log4perl::Appender> and <https://metacpan.org/pod/Log::Dispatch::Email#SYNOPSIS> and <https://metacpan.org/pod/Log%3A%3ALog%34perl#Appenders> and <https://wikitech.wikimedia.org/wiki/Help:Toolforge/Email> and <https://www.perlmonks.org/?node_id=1091507> and <https://metacpan.org/pod/Log::Log4perl::Appender::SMTP>
- [x] Can `use 5.036` since we know the k8s image guarantees 5.36(.0), so yay `say`
  - [ ] Consider `try/catch`.  Not experimental in 5.40
- [ ] Maybe also more logging for things like proveMe?  Can rely on filelog, especially if not redirecting output since no emails that way.
- [ ] Consider retry?  Or does it just complicate my set up?
- [ ] Catch login errors?  Something weird.
- [ ] Note temporary access grants?
- [ ] It's possible for long- or slow-running tests to fail on `withTimestamp`, if the two calls to `localtime` are separated.  This is bad but also stupidly pointless.  I don't feel like using or adding `Test::MockModule` to the cpanfile here, so the thing to do is probably add `$now //= time;` to the subroutine, and invoke `localtime $now` there, then do the same in the unit test, defining e.g. `my $fixed_time = time;` so that everything runs at the same time.  But then we don't have perfect coverage, unless we test everything that leads to the same issue!  Can just ignore the coverage there.
- [ ] Separate warn/error-only log?

- [ ] Highlighter script: Deal with e.g. Template:@BAG.  Highlighting can be weird, plus userinfo stuff?  Bah.

## Main script

- Split out main loop somehow
- [ ] Possible to improve note creation?
- [ ] If I completely rework the main loop for each group, the note can just be saved, and can use that for the email/output message?  Would avoid some extraneous stuff (`@localChange`, `@wikiChange`, etc.)
- [ ] Maybe split cmpJSON?  Why?  Figure out JSON::MaybeXS, etc.  Tricky.
- [ ] Somehow handle MediaWiki::API stuff, maybe OO?  Ugh
- [ ] Log::Log4perl stuff only in main script, getConfig, and various API-related things.  Could do that only in separate module?  Stupid?  Definitely stupid.  But maybe a way to handle config...?
- [ ] Test `File::Slurper` imports, and better check in main script (`-R`, `-W`, `-e`, `-f`, `-s`).  See <https://rt.cpan.org/Public/Bug/Display.html?id=114341> and <https://github.com/Leont/file-slurp-sane/issues/9>

## ArbCom Members

- [ ] So, in at least one instance (<https://en.wikipedia.org/w/index.php?title=Wikipedia%3AArbitration_Committee%2FMembers.json&diff=1394295840&oldid=1389500253>) the JSON lists all members including the outgoing as `active`, which is fair-ish.  Is it worth changing things to include outgoing in the list of highlighted members?  Maybe get input on that?  Would be a change but if that's the way the JSON is going to be it's unavoidable.  Also means the max arbs limit doesn't work.
- [ ] Watch log for ArbCom warnings.
- [ ] If/when the JSON ArbCom members list is official, switch to using the JSON as accepted answer in `chooseArbCom`, not the wikitext.
- [ ] Eventually retire `findArbComMembers`, `20-findArbComMembers.t`, the txt files, and then `chooseArbCom`.
  - [ ] Anything I'll miss in those text files?

## Speedups

- [ ] Combine the two main queries?  Yes I think so: it would require reworking @rights/$groups handling and all that, but should make things faster since the queries are the only real bottlenecks, plus it's nicer!
  - Basically: Combine into one big query, then split and shunt off to new subroutines.
- [ ] Rework `getCurrentGroups` to just be API stuff, thus pulling out group processing?  Will need an intermediate storage hash, but especially if the page content query is combine (as above) then it would be cleaner, with fewer subs and the like.  Should make testing some stuff easier.  Likewise, connects with some ideals of removing more and more stuff from being connected to the API.
- [ ] Is it faster to query for `auprop=>'groups'` as I do currently, or is it faster to query for `auprop=>'rights'`?  The former might be slower on the server side, but the latter would require going through a lot of different arrays to look for the few that I need...
