<table border="0">
  <tr>
    <td>
      <!-- VERSION -->v6.05.26<br>
      <!-- DATE -->27-May-2026<br>
      Windows<br>
      <a href="https://landenlabs.com">Home</a>
    </td>
    <td>
      <a href="https://landenlabs.com">
        <img src="screens/landen_labs_300.webp" width="300" alt="LanDen Labs">
      </a>
    </td>
  </tr>
</table>

# llwatch
![https://landenlabs.com/console/llwatch/llwatch64.png](https://landenlabs.com/console/llwatch/llwatch.jpg)

Windows / DOS   Watch program execution similar to unix / linux watch command

LLWatch repeats execution of a DOS command and monitors its console output.
Optionally homing the cusor and highlighting changes.

 [![Build status](https://github.com/landenlabs/llwatch/actions/workflows/build.yml/badge.svg)](https://github.com/landenlabs/llwatch/actions/workflows/build.yml)


Visit home website

[https://landenlabs.com](https://landenlabs.com)


Help Banner:
<pre>
LLWatch <!-- VERSION -->v6.05.26<!-- DATE -->27-May-2026
By: Dennis Lang
https://landenlabs.com/

SUMMARY:
  Watch - execute a program periodically, showing output

USAGE:
  llwatch [-dhv] [-t #lines][-b #lines] [-n &lt;seconds&gt;] -- &lt;command&gt;

DESCRIPTION:  Watch runs command repeatedly, displaying its output. This allows you to
  Watch the program output change over time. By default, the program is run
  every 2 seconds.

  -d  Disable highlighting the differences between successive updates.
  -h  Home cursor between updates
  -n &lt;seconds&gt; Specify update interval, default 2 seconds
  -t &lt;#lines&gt; Limit output to top # lines, default is 20
  -b &lt;#lines&gt; Limit output to bottom # lines, default is all
  -v  Toggle verbose output
  -g &lt;pattern&gt; Match grep pattern for line to show.
  -r &lt;replace&gt; Use with -g and perform replacement per line.

EXAMPLES:
    To watch the contents of a directory change, you could use:
       llwatch -- cmd /c dir *.txt
    To monitor time
       llwatch -h -- cmd /c "time / t"

    Use find to filter command output
       llwatch -- cmd /c "c:\Windows\System32\tasklist.exe | find "Console""
    Use built-in grep filter to file command output
       llwatch -g Console -- c:\Windows\System32\tasklist.exe
</pre>

Help banner

![https://landenlabs.com/console/llwatch/help.png](https://landenlabs.com/console/llwatch/help.png)

Example of scrolling output and highlighted changes:

![https://landenlabs.com/console/llwatch/tasklist.png](https://landenlabs.com/console/llwatch/tasklist.png)

Example of updating screen with 'home screen' enabled:

![https://landenlabs.com/console/llwatch/refresh.gif](https://landenlabs.com/console/llwatch/refresh.gif)
