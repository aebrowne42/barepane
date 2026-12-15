Put driver folders here (.inf files plus everything next to them) and Build.ps1
adds them to the image. Installers (.exe) won't work; extract them first.

To copy every driver from a PC that already works, run this there, elevated:

    Export-WindowsDriver -Online -Destination C:\barepane\drivers
