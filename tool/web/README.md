# Songs of the browser version

Run in this folder, about 15 minutes in all:

    python3 collect_songs.py && python3 collect_artists.py && python3 make_catalog.py ../../web/data/catalog.json

Delete `songs.pkl` and `artists.pkl` first to get new songs. Names in `artists.txt` can be added freely.

`make_podcasts.py` writes the podcasts, in about two minutes and without the steps above.
