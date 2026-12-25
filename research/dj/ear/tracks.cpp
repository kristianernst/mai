// Stream the December Discogs XML once. Ignore descriptions, imagery, video, notes and user fields.
// Only main releases and track-level performances on various-artist compilations are useful.
#include <fstream>
#include <iostream>
#include <string>
#include <string_view>
#include <vector>
#include <zlib.h>
#include <chrono>
#include <thread>
using namespace std;
using View = string_view;

static View between(View s, View a, View b) {
    auto pos = s.find(a);
    if (pos == s.npos) return {};
    pos += a.size();
    auto end = s.find(b, pos);
    return end == s.npos ? View{} : s.substr(pos, end - pos);
}
static bool safe(View s) { return !s.empty() && s.size() < 260 && s.find_first_of("\t\r\n<") == s.npos; }
static void capture(View r, ostream& songs, ostream& comps) {
    View id = between(r, "<release id=\"", "\"");
    bool main = r.find("<master_id is_main_release=\"true\">") != r.npos;
    bool various = r.find("<artists><artist><id>194</id>") < 60;
    if (!safe(id) || (!main && !various)) return;
    View title = between(r, "<title>", "</title>");
    if (various && (!safe(title) || r.find("<description>Compilation</description>") == r.npos)) return;
    View tracks = between(r, "<tracklist>", "</tracklist>");
    while (!tracks.empty()) {
        auto end = tracks.find("</track>");
        if (end == tracks.npos) break;
        View t = tracks.substr(0,end);
        tracks.remove_prefix(end+8);
        View name = between(t,"<title>","</title>");
        if (!safe(name)) continue;
        View credited = between(t,"<artists>","</artists>");
        if (various) {
            View artist = between(credited, "<id>", "</id>");
            if (safe(artist)) comps << id << '\t' << title << '\t' << artist << '\t' << name << '\n';
        } else if (credited.empty()) {
            bool vocal = t.find("<role>Lyrics By") != t.npos || t.find(", Lyrics By") != t.npos ||
                         t.find("<role>Vocals") != t.npos || t.find("<role>Lead Vocals") != t.npos ||
                         t.find("<role>Rap") != t.npos || t.find(", Lead Vocals") != t.npos;
            songs << id << '\t' << name << '\t' << vocal << '\n';
        }
    }
}

int main(int argc, char **argv) {
    if (argc != 4) return 1;
    gzFile input = gzopen(argv[1],"rb");
    if (!input) return 1;
    gzbuffer(input, 1<<20);
    ofstream songs(argv[2]), comps(argv[3]);
    vector<char> buf(1<<20);
    string chunk;
    int attempts=0;
    while (true) {
        int n = gzread(input,buf.data(),buf.size());
        if (n < 0 || !songs || !comps) return 2;
        if (n == 0) {
            if (chunk.find("</releases>") != string::npos) break;
            if (++attempts > 45) return 3;
            this_thread::sleep_for(chrono::seconds(1));
            gzclearerr(input);
            continue;
        }
        attempts=0;
        chunk.append(buf.data(),n);
        size_t start=0, end;
        while ((end=chunk.find("</release>",start)) != string::npos) {
            capture(View(chunk).substr(start,end-start), songs, comps);
            start=end+10;
        }
        chunk.erase(0,start);
        if (chunk.size() > 64000000) return 4;
    }
    return gzclose(input) == Z_OK ? 0 : 5;
}
