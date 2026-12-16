#include "../../native/PartySwap/engine.hpp"
#include <cassert>
#include <cstdio>
#include <cstring>
using namespace party;

struct Buffer {
    alignas(16) std::array<Byte,0x500> data{};
    Ptr p() {return reinterpret_cast<Ptr>(data.data());}
    template<class T> void set(int off,T value) {std::memcpy(&data[off],&value,sizeof(value));}
};
struct Fake {
    Buffer owner,field,panel,editor,manager,playable,player,followers;
    Party current{},start{};
    int scenario=0,checks=0,commits=0,requests=0;
    template<class T> static Ptr ptr(T& a){return reinterpret_cast<Ptr>(&a);}
    bool live(Ptr o) const{return !!o;}
    bool isMethod(Ptr,int,Ptr) const{return true;}
    bool editorOK(Ptr p){return p==editor.p();}
    bool fieldAllowed(Ptr){return scenario!=7;}
    Ptr fieldRoster(Ptr){return scenario==10 && checks ? 0 : ptr(current);}
    Ptr displayRoster(Ptr){return scenario==23 ? 0 : ptr(current);}
    void requestState(Ptr p,int state){
        assert(p==manager.p() && state==14 && number(p,0x38)==0);
        assert(commits==requests+1 && current.front==start.back && current.back==start.front);
        ++requests;
        if(scenario!=24) manager.set(0x38,state);
    }
    bool currentRoster(Ptr p){return p==ptr(current) && scenario!=14;}
    Ptr viewMethods() const{return 99;}
    bool validate(CheckRequest& request){
        // Simulate the game's actual lookup, even for empty/large slots.
        auto view=at(ptr(request),0xf8);
        assert(at(view)==99 && at(view,8)==start.back[0].object);
        assert(request.view->candidate.same(start.exchanged()));
        assert(current.same(start));
        ++checks;
        if (scenario==11) ++current.mode;
        if (scenario==12) panel.set(0x100,editor.p());
        if (scenario==13) request.view->candidate.front={};
        if (scenario==26) manager.set(0x38,13);
        return scenario!=5;
    }
    void sync(Ptr p){
        assert(p==ptr(current) && current.same(start.exchanged()));
        ++commits;
        if (scenario==15) ++current.mode;
        if (scenario==16) current.context=field.p();
        if (scenario==25) manager.set(0x38,10);
    }
    Scene setup(int n) {
        scenario=n;
        Scene s{Field,owner.p(),field.p()};
        for(unsigned i=0;i<4;i++){
            start.front[i]={i+1,i+101};start.back[i]={i+5,i+105};
        }
        start.mode=2;start.padding=987;start.context=field.p();
        owner.set(0xc0,field.p());field.set(0x110,owner.p());owner.set(0x80,panel.p());
        field.set(0xe0,manager.p());field.set(0xc8,player.p());player.set(0x330,player.p());
        field.set(0xd8,followers.p());field.set(0xe8,field.p());playable.set(0x28,field.p());
        manager.set(0x28,playable.p());manager.set(0x30,field.p());manager.set(0x3c,9);
        switch(n){
        case 1:start.back={};break;
        case 2:start.front={};break;
        case 3:start.back[1]=start.front[3];break;
        case 4:start.back[1]={};start.back[3]={};start.front[0]={};break;
        case 6:panel.set(0x100,editor.p());break;
        case 8:s.mode=Menu;break;
        case 9:s.mode=Battle;break;
        case 16:start.context=0;break;
        case 17:start.back[1]=start.back[0];break;
        case 18:panel.set(0x100,editor.p());editor.set(8,Byte(9));break;
        case 19:field.set(0x110,Ptr(0));break;
        case 20:manager.set(0x38,13);break;
        case 21:manager.set(0x3c,14);break;
        case 22:field.set(0xd8,Ptr(0));break;
        case 27:manager.set(0x40,player.p());break;
        case 28:manager.set(0x30,player.p());break;
        case 29:player.set(0x330,Ptr(0));break;
        }
        current=start;
        return s;
    }
};

int main(){
    const int expected[]={Finished,Empty,Empty,Invalid,Finished,Declined,Busy,NotReady,
        NotReady,NotReady,Changed,Changed,Changed,Declined,Invalid,Unverified,Finished,
        Finished,Finished,NotReady,NotReady,NotReady,NotReady,Invalid,RefreshFailed,
        RefreshFailed,Changed,NotReady,NotReady,NotReady};
    for(int n=0;n<int(std::size(expected));++n){
        Fake h;
        Engine<Fake> engine{h};
        Scene s=h.setup(n);
        const Party before=h.start;
        assert(engine.exchange(s)==expected[n]);
        assert(h.current.padding==987);
        if (expected[n]==Finished) {
            assert(h.requests==1 && number(h.manager.p(),0x38)==14);
            assert(engine.exchange(s)==NotReady && h.requests==1);
            h.manager.set(0x38,0);
            assert(h.checks==1 && h.commits==1 && h.current.context==h.field.p());
            assert(h.current.front==before.back && h.current.back==before.front);
            h.start=h.current;
            assert(engine.exchange(s)==Finished && h.commits==2 && h.requests==2);
            assert(h.current.front==before.front && h.current.back==before.back);
        } else if(n==15 || n==24 || n==25) {
            assert(h.commits==1 && h.current.front==before.back);
            assert(h.requests==(n==24 ? 1 : 0));
            if (n==25) assert(number(h.manager.p(),0x38)==10);
        } else {
            assert(h.commits==0 && h.requests==0);
            if (n==11) {assert(h.current.mode==before.mode+1);--h.current.mode;}
            assert(h.current.same(before));
        }
    }
    puts("PASS: 30 field cases including ChangeCharacter, pending encounter, missing followers, repeat suppression and readback.");
}
