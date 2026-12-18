"""Route ownership, defaults, explicit use, post-story gated graduation care."""
import unittest
import test_completed_points
import test_completed_view
import test_field_planner


class GraduationTraining(unittest.TestCase):
    entry_vm = test_field_planner.FieldPlannerTests.entry_vm

    def plan(self):
        vm = test_field_planner.FieldPlannerTests.workspace(self, True)
        vm.execute("""
            first=r.snapshot().monsters[1]
            first.size,first.personality,first.level='S','情熱家',100
            first.baseStats={1381,867,316,369,604,745}
            stock,used=1,0
            function r.items(raw,m)
                assert(not raw.nativeRoster and m==first)
                return {super2=stock}
            end
            function r.useItem(raw,m,key)
                assert(not raw.nativeRoster and m==first and key=='super2')
                used,stock=used+1,stock-1
                m.baseStats[2]=877
                return true,'ok'
            end
            keys[6](); advance()
            assert(ui and ui.model.screen=='builds',trace())
            viewport={IsValid=function() return true end}
            require('UEHelpers').GetGameViewportClient=function() return viewport end
            function open()
                fire('openItems',{uid=first.id,slot=1})
                assert(ui and ui.model.screen=='trainingItems',trace())
                require('mouse_panel').page(ui)
                return require('mouse_panel').selected(ui)
            end
        """)
        return vm

    def test_field_plan_uses_active_viewport_not_only_streamed_floor(self):
        for location in ('viewport','controller','parents'):
            with self.subTest(location=location):
                vm=self.plan()
                vm.globals().location=location
                vm.execute("""
                    require('game_language').inField=function(_,owner)
                        return location=='controller' and owner==pc or location=='viewport' and owner==viewport
                    end
                    if location=='parents' then things.LevelMonsterMating={level} end
                    local row=open()
                    assert(row and not row.detailActions[1].disabled,trace())
                    fire('itemUse','super2')
                    assert(used==1 and stock==0 and first.baseStats[2]==877,trace())
                    local receipt=require('mouse_panel').selected(ui).sections[1]
                    assert(receipt.role=='ok' and receipt.text:find('867 → 877',1,true))
                    fire('itemBack')
                    assert(ui.model.screen=='builds' and started==0 and flagsRead==0,trace())
                """)

    def test_non_field_plan_shows_read_only_inventory_without_closing(self):
        self.plan().execute("""
            require('game_language').inField=function() return false end
            local row=open()
            assert(row.detailActions[1].disabled and row.sections[1].role=='warn')
            assert(row.sections[1].text==require('training_text').message('readOnly'))
            fire('itemUse','super2')
            assert(used==0 and ui.model.screen=='trainingItems' and started==0)
            fire('itemBack')
            assert(ui.model.screen=='builds' and not trace():find('search stopped',1,true),trace())
        """)

    def test_inventory_error_and_loss_of_location_keep_panel_and_never_write(self):
        for scenario in ('read','focus','uncertain'):
            with self.subTest(scenario=scenario):
                vm=self.plan()
                vm.globals().scenario=scenario
                vm.execute("""
                    local valid=true
                    require('game_language').inField=function() return valid end
                    if scenario=='read' then r.items=function() return nil,'unavailable' end end
                    open()
                    if scenario=='focus' then valid=false end
                    if scenario=='uncertain' then
                        r.useItem=function() used=used+1; return nil,'uncertain' end
                    end
                    fire('itemUse','super2')
                    fire('itemUse','super2')
                    assert(ui and ui.model.screen=='trainingItems' and not trace():find('search stopped',1,true),trace())
                    assert(used==(scenario=='uncertain' and 1 or 0) and started==0)
                    if scenario~='focus' then assert(#ui.model.rows==0 and ui.model.emptyText:find('F6',1,true)) end
                    fire('itemBack')
                    assert(ui.model.screen=='builds',trace())
                """)

    def setup_training(self):
        test_completed_points.CompletedPointsTests.setUp(self)
        self.vm.execute("""
            require('synth_locale').set('zh-Hans')
            T=require('training_items')
            calls={}
            bag={S=3,['冷静']=1,seed2=9,super5=12,skill=13,postgame=true}
            options={monsterConsent=true}
            function bridge.items(now,m)
                assert(m==body and now==raw)
                local stock={}
                for k,v in pairs(bag) do stock[k]=v end
                return stock
            end
            function bridge.useItem(now,m,key)
                assert(m==body and now==raw)
                assert(body.favorite and body.completed and bag[key]>0)
                calls[#calls+1]=key
                if rejectItem then return nil,rejectItem end
                bag[key]=bag[key]-1
                local fresh={}
                for k,v in pairs(body) do fresh[k]=v end
                if key=='S' then fresh.size=key else fresh.personality=key end
                fresh.pairIdentity=body.pairIdentity..'1'
                body=fresh
                raw={pairSession='11',nativeRoster=true,monsters={body,nature}}
                return true,'ok'
            end
            function train()
                return T.train(raw,ledger,db,options,log,nil,function() return raw end)
            end
        """)

    def test_lock_sp_size_book_in_order_then_no_repeat(self):
        self.setup_training()
        self.vm.execute("""
            p.builds[1].skills={'b','c','a'}
            archive()
            assert(ledger:choose(body,'display-only'))
            local live,changed=train()
            assert(live==raw and changed and body.unspent==0)
            assert(body.skills[2].points==100 and body.skills[3].points==30)
            assert(body.size=='S' and body.personality=='冷静')
            assert(calls[1]=='S' and calls[2]=='冷静' and #calls==2)
            assert(bag.S==2 and bag['冷静']==0 and bag.seed2==9 and bag.super5==12 and bag.skill==13)
            assert(ledger:verified(body) and body.completed and body.favorite)
            assert(train()==raw and #calls==2 and #requests==1)
        """)

    def test_next_pair_after_automatic_newborn_training(self):
        for scenario in ("both", "size", "book", "points", "failed", "replaced", "other"):
            with self.subTest(scenario=scenario):
                self.setup_training()
                self.vm.globals().scenario = scenario
                self.vm.execute("""
                    local a,b=mon("11","P","a","c"),mon("12","Q","b","other")
                    local c,d=mon("13","P","a","extra"),mon("14","Q","b","other")
                    raw.monsters,raw.registered={a,b,c,d},{P=true,Q=true}
                    for i,m in ipairs(raw.monsters) do m.pairIdentity=tostring(i+15) end
                    local first={a=a.id,b=b.id,species="D",skills={"a","b","c"},skillPoints={30,0,0}}
                    local second={a=c.id,b=d.id,species="Z",skills={"a","b"},skillPoints={0,0}}
                    local job=assert(B.prepare({first,second},raw,"room",p))
                    assert(B.confirm(job,raw,"room"))
                    assert(B.advance(job,raw,"room",0,function() return true,nil,body.id end))
                    body.level=1
                    raw.monsters={body,c,d}
                    assert(B.advance(job,raw,"room",1,nil,false,"ranch"))
                    assert(F.newborn(raw,job,db,log,ledger))
                    assert(body.completed and B.recheck(job,raw))
                    local prior=job.identities[body.id]
                    options.buildAutoSize=scenario~='book' and scenario~='points'
                    options.buildAutoNature=scenario~='size' and scenario~='points'
                    local function read()
                        raw.monsters,raw.registered={body,c,d},{P=true,Q=true}
                        if scenario=='failed' then return nil end
                        if scenario=='other' then c.pairIdentity='replacement' end
                        return raw
                    end
                    local function trainOne(current,id)
                        if scenario=='replaced' then
                            body.pairIdentity='replacement'
                            raw={nativeRoster=true,pairSession='11',monsters={body,c,d}}
                            assert(ledger:bind(raw))
                            return raw
                        end
                        return T.train(current,ledger,db,options,log,id,read)
                    end
                    local live=B.trainNewborn(job,raw,ledger,trainOne)
                    if scenario=='failed' or scenario=='replaced' then
                        assert(not live and job.identities[body.id]==prior and not B.recheck(job,raw))
                        return
                    end
                    assert(live and job.identities[body.id]==body.pairIdentity)
                    assert((prior==body.pairIdentity)==(scenario=='points'))
                    assert(#calls==(scenario=='points' and 0 or (scenario=='size' or scenario=='book') and 1 or 2))
                    local submitted=false
                    local ok=B.advance(job,live,"room",2,function(row)
                        submitted=row.a==c.id and row.b==d.id
                        return true
                    end)
                    assert(ok==(scenario~='other') and submitted==ok)
                """)

    def test_rework_member_does_not_spend_skill_points_or_items(self):
        self.setup_training()
        self.vm.execute("""
            archive()
            local token=assert(body.completionToken)
            options.builds={[2]={species=body.kind,rework=token}}
            local live,changed=train()
            assert(live==raw and not changed and body.unspent==130)
            assert(#requests==0 and #calls==0 and bag.S==3 and bag['冷静']==1)
            options.builds[2].rework=nil
            assert(train() and #requests==1 and #calls==2)
        """)

    def test_stock_allows_training_before_or_without_story_proof(self):
        for flag in ("false", "nil", "true"):
            self.setup_training()
            self.vm.execute("bag.postgame=" + flag + """
                archive()
                assert(train()==raw and #calls==2 and body.size=='S' and body.personality=='冷静')
                assert(train()==raw and #calls==2 and not body.trainingNotice)
            """)

    def test_shop_retry_and_no_ambiguous_replay(self):
        self.setup_training()
        self.vm.execute("""
            archive()
            bag.postgame=false
            bag.S=0
            assert(train()==raw and #calls==1 and body.personality=='冷静')
            assert(body.trainingNotice:find('通关'))
            assert(body.trainingNotice:find('S') and body.trainingNotice:find('枯木') and body.trainingNotice:find('F6'))
            bag.S=1
            assert(train()==raw and #calls==2 and body.size=='S' and not body.trainingNotice)
            bag['冷静']=2
            body.personality='普通'
            rejectItem='uncertain'
            local ok,why=train()
            assert(not ok and why=='uncertain' and #calls==3)
        """)

    def test_no_consumption_for_manual_locks_disabled_options_or_incomplete_lineage(self):
        self.setup_training()
        self.vm.execute("""
            assert(F.manual(raw,body,log,ledger))
            assert(train()==raw and #calls==0 and #requests==0)
            assert(ledger:remove(body))
            assert(F.refresh(raw,p,db,log,ledger))
            assert(not body.completed and train()==raw and #calls==0 and #requests==0)
        """)
        self.setup_training()
        self.vm.execute("""
            body.parents,body.grandparents={},{}
            assert(F.refresh(raw,p,db,log,ledger))
            assert(train()==raw and not body.completed and #calls==0 and #requests==0)
            perfect()
            archive()
            options.buildAutoSize,options.buildAutoNature,options.buildAutoPoints=false,false,false
            assert(train()==raw and #calls==0 and #requests==0)
            options.buildAutoSize=true
            body.party=true
            assert(train()==raw and #calls==0 and body.trainingNotice:find('牧场'))
            body.party=false
            assert(train()==raw and #calls==1 and calls[1]=='S' and #requests==0)
        """)

    def test_switches_round_trip_and_do_not_break_older_preferences(self):
        self.setup_training()
        self.vm.execute("""
            local prefs=require('synthesis_settings').open(path)
            local s=assert(prefs:read())
            assert(s.buildMaxPlus and s.buildAutoPoints and s.buildAutoNature and s.buildAutoSize)
            for _,k in pairs(require('training_text').keys) do
                local next=assert(prefs:setTraining(k,false,s.generation))
                assert(not prefs:setTraining(k,true,s.generation))
                s=assert(prefs:read())
                assert(next.generation==s.generation and not s[k] and s.buildMaxPlus)
                assert(not prefs:quota('@settings.'..k,3))
            end
            assert(not (s.buildAutoNature or s.buildAutoPoints or s.buildAutoSize))
            s=assert(prefs:setTraining('buildAutoSize',true,s.generation))
            assert(s.buildAutoSize and not s.buildAutoNature and not s.buildAutoPoints)
        """)

    def room(self):
        vm=test_completed_view.CompletedViewTests.room(self)
        vm.execute("""
            local r=require('roster')
            first.size,first.personality='S','普通'
            first.baseStats={100,101,102,103,104,105}
            stock=2
            used=0
            function r.items(snapshot,m)
                assert(m==first)
                return {seed3=stock,S=1,L=2,['普通']=1}
            end
            function r.useItem(snapshot,m,key)
                assert(m==first and not first.completed and key=='seed3' and stock>0)
                stock,used=stock-1,used+1
                m.baseStats[3]=m.baseStats[3]+3
                return true,'ok'
            end
            ui.dispatch('openItems',{uid=first.id})
            assert(ui.model.screen=='trainingItems' and #ui.model.rows==4 and used==0)
        """)
        return vm

    def test_one_per_click_no_duplicate_then_return_to_same_monster(self):
        self.room().execute("""
            ui.dispatch('itemUse','seed3')
            assert(first.baseStats[3]==105 and used==1 and stock==1 and ui.selected=='seed3')
            local receipt=P.selected(ui).sections[1]
            assert(receipt.role=='ok' and receipt.text:find('102 → 105',1,true))
            ui.dispatch('itemUse','seed3')
            assert(first.baseStats[3]==108 and used==2 and stock==0)
            assert(P.selected(ui).detailActions[1].disabled)
            ui.dispatch('itemBack')
            assert(ui.model.screen=='completed' and ui.facet=='add' and P.selected(ui).id==first.id)
            assert(marks==0 and started==0)
        """)

    def test_unavailable_is_distinct_from_capped_and_does_not_retry(self):
        self.room().execute("""
            local r=require('roster')
            local text=require('training_text')
            r.useItem=function() used=used+1; return nil,'unavailable' end
            ui.dispatch('itemUse','seed3')
            local receipt=P.selected(ui).sections[1]
            assert(receipt.role=='warn' and receipt.text==text.message('unavailable'))
            assert(receipt.text~=text.message('noeffect') and receipt.text:find('F6',1,true))
            assert(used==1 and stock==2 and first.baseStats[3]==102)
        """)

    def test_receipt_needs_effect_and_single_debit_on_same_monster(self):
        self.room().execute("""
            local t=require('training_items')
            local function receipt(after,remaining)
                after.id,after.kind=after.id or first.id,first.kind
                first.unspent=7
                return t.receipt(first,after,'superSkill',2,remaining)
            end
            assert(not receipt({unspent=8},0))
            assert(not receipt({unspent=8},2))
            assert(not receipt({id='other',unspent=8},1))
            assert(not receipt({unspent=7},1))
            assert(receipt({unspent=8},1):find('SP 7 → 8',1,true))
            local other={id=first.id,kind=first.kind,size='L',personality='冷静'}
            assert(t.receipt(first,other,'L',2,1):find('S → L',1,true))
            assert(t.receipt(first,other,'冷静',2,1):find(' → ',1,true))
            assert(not t.receipt(first,other,'情熱家',2,1))
        """)

    def test_stale_identity_or_inventory_cancels_before_native_use(self):
        for change in ("stock=1","replaceIdentity('member')","replaceIdentity('save')"):
            with self.subTest(change=change):
                self.room().execute(change+";ui.dispatch('itemUse','seed3');assert(used==0 and started==0)")

    def test_changed_inventory_updates_visible_quantity_without_spending(self):
        self.room().execute("""
            stock=1
            ui.dispatch('itemUse','seed3')
            local row=P.selected(ui)
            assert(row.sections[1].role=='warn' and row.sections[1].text==require('training_text').message('stockChanged'))
            assert(row.label:find('× 1',1,true) and used==0 and stock==1)
            ui.dispatch('itemUse','seed3')
            assert(used==1 and stock==0 and P.selected(ui).detailActions[1].disabled)
        """)

    def test_missing_target_shows_stale_notice_no_silent_exit_or_spending(self):
        self.plan().execute("""
            fire('openItems',{uid='missing',slot=1})
            assert(ui.model.screen=='trainingItems' and #ui.model.rows==0)
            assert(ui.model.emptyText==require('training_text').words().check)
            fire('itemUse','super2')
            fire('itemBack')
            assert(ui.model.screen=='builds' and used==0 and started==0)
        """)

    def test_toggling_each_setting_from_menu(self):
        self.room().execute("""
            ui.dispatch('monsterSettings')
            local prefs=require('synthesis_settings').open()
            for action,key in pairs(require('training_text').keys) do
                assert(ui.model.screen=='monsterSettings' and #ui.model.fields==10 and ui.model.fields[3].id=='buildsEnabled' and ui.model.fields[6].id=='buildSeedMode')
                assert(prefs:read()[key])
                ui.dispatch(action)
                assert(not prefs:read()[key])
            end
        """)
