"""The batch review counts carriers of the trees actually selected for birth."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class BatchReviewTests(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path; require('synth_locale').set('zh-Hans')
            ui=require('workshop_ui')
            function parent(id,trees)
                local m={id=id,kind='p',level=30,plus=0,unspent=100,skills={}}
                for i,tree in ipairs(trees) do m.skills[i]={id=tree,points=i} end
                return m
            end
            local parents={parent('a',{'H1','H2','Carry'}),parent('b',{'H2','Old'}),
                parent('c',{'H3','Old','Carry'}),parent('d',{'Ward'}),parent('spare',{'Old','H2'})}
            search={db={species={p={name='亲本'}},skills={}},eligible=parents,byId={}}
            for _,m in ipairs(parents) do search.byId[m.id]=m end
            for id,name in pairs({H1='HP提升1',H2='HP提升2',H3='HP提升3',Old='智力提升4',
                New='火焰防护',Carry='防御力提升4',Ward='支援者'}) do search.db.skills[id]={name=name} end
            first={a='a',b='b',name='子代一',rank=1,skills={'H2','New','Carry'},spend=12,
                upgrades={'ignored'},graduates={'ignored'},combinations={'ignored'}}
            second={a='c',b='d',name='子代二',rank=1,skills={'H2','New','Ward'},spend=9}
            function entries(list)
                local result={}
                for _,entry in ipairs(list) do result[#result+1]=entry.name..' x'..entry.count end
                return table.concat(result,'、')
            end
        """)

    def test_sum_cancels_between_pairs_and_counts_each_parent_including_zero_point_trees(self):
        self.vm.execute("""
            search.byId.a.skills[1].points=0
            local rows={first,second}
            local action=assert(ui.batchConfirmation(search,rows))
            assert(action.destructive and action.reviewRows==rows)
            assert(action.confirmText:find('2 对',1,true) and action.confirmText:find('4 只',1,true)
                and action.confirmText:find('21 技能点',1,true))
            assert(entries(action.skillChanges.decreases)=='HP提升1 x1、HP提升3 x1、防御力提升4 x1、智力提升4 x2')
            assert(entries(action.skillChanges.increases)=='火焰防护 x2')
        """)

    def test_f9_stock_includes_protected_carriers_and_recomputes_after_exclusion(self):
        self.vm.execute("""
            local spare=parent('protected',{'New','Old'})
            spare.protected=true
            search.raw={monsters={table.unpack(search.eligible)}}
            table.insert(search.raw.monsters,spare)
            local function review(rows)
                local action=assert(ui.batchConfirmation(search,rows))
                return require('preview_pages').batchReview(action)
            end
            local pages=review({first,second})
            assert(pages[1]:find('HP提升1　×1  ·  剩 0 份',1,true))
            assert(pages[1]:find('智力提升4　×2  ·  剩 2 份',1,true))
            assert(pages[2]:find('火焰防护　×2  ·  共 3 份',1,true))
            pages=review({first})
            assert(pages[1]:find('智力提升4　×1  ·  剩 3 份',1,true))
            assert(pages[2]:find('火焰防护　×1  ·  共 2 份',1,true))
        """)

    def test_review_reports_actual_graduate_change_and_distinct_new_species(self):
        self.vm.execute("""
            search.index={terminal={Old=true,New=true,Carry=true}}
            search.raw={registered={known=true},monsters=search.eligible}
            first.species='unknown'; second.species='unknown'
            local msg=assert(ui.batchConfirmation(search,{first,second})).confirmText
            assert(msg:find('毕业树净减 1 份',1,true))
            assert(msg:find('补齐此前未持有的毕业树 1 种',1,true))
            assert(msg:find('预计新开图鉴 1 种',1,true))
            search.raw.registered.unknown=true
            assert(not ui.batchConfirmation(search,{first}).confirmText:find('图鉴',1,true))
        """)

    def test_first_x_unlock_discloses_reserved_copies_and_last_talent_before_confirming(self):
        self.vm.execute("""
            local L=require('synth_locale')
            search.raw={registered={},monsters=search.eligible}
            search.db.species.X={name='Dragon',rank='X'}
            first.species,first.wantedTarget,first.wantedFinal='X','X',true
            -- Both parents have H2, the offspring keeps one copy.
            first.xReserveLoss={H1=1,H2=1,Old=1}
            local p={scope={mode='all',base={first,second},byParent={a=first,c=second}},
                rows={first,second},actionable=true,search=search}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local model=ui.preview(p)
                local warning=model.rows[1].sections[1]
                assert(warning.kind=='xReserveLoss' and warning.role=='warn',code)
                assert(warning.label:find('3',1,true) and warning.text:find('HP提升2 −1',1,true),code)
                assert(model.previewNotice and model.description:find(warning.label,1,true),code)
                assert(model.rows[2].sections[1].kind~='xReserveLoss')
                local action=model.actions[#model.actions]
                assert(action.xReserveWarning:find('HP提升1',1,true) and
                    not action.xReserveWarning:find('HP提升2',1,true),code)
                assert(action.confirmText:find(action.xReserveWarning,1,true),code)
                local report=action.reviewSummary
                assert(report.reserveTitle==warning.label and #report.reserveDetails==1,code)
                -- H2 is replenished by the other birth. Its net change is
                -- zero, yet its reserve cost must still be visible.
                assert(report.reserveDetails[1]:find(warning.text,1,true),code)
                assert(report.reserveDetails[1]:find(L.t('将失去最后一份','Last copy lost')..'  HP提升1',1,true),code)
                assert(not entries(action.skillChanges.decreases):find('HP提升2',1,true),code)
                local plain=ui.batchConfirmation(search,{second})
                assert(not plain.xReserveWarning and plain.confirmLabel~=action.confirmLabel,code)
                local guide=require('workshop_guide').model('wanted')
                assert(guide.rows[5].sections[1].text:find(require('priority_view').xReserveHelp(),1,true),code)
                local limits=guide.rows[4].sections[1].text
                assert(limits:find('50',1,true) and not limits:find('99',1,true),code)
            end
            -- A second unfinished goal puts the compact route banner in
            -- the usual summary's place. The reserve warning must survive.
            search.db.species.Y={name='Other',rank='X'}
            search.wanted={'X','Y'}
            search.wantedRoute={goals={X={ready=1},Y={manual=true,blockers={missing=true}}},rows={first}}
            local banner=ui.preview(p)
            assert(banner.routeNotice.brief:find(banner.rows[1].sections[1].label,1,true)==1)
            search.wanted,search.wantedRoute=nil,nil
            second.skills={'H1','New','Ward'}
            local restored=ui.batchConfirmation(search,{first,second})
            assert(restored.xReserveWarning and not restored.xReserveWarning:find('HP提升1',1,true))
            p.rows,p.scope.byParent={second},{c=second}
            local excluded=ui.preview(p)
            assert(not excluded.previewNotice and excluded.rows[1].sections[1].kind~='xReserveLoss')
            assert(not excluded.actions[#excluded.actions].xReserveWarning)
        """)

    def test_build_and_x_reserve_warnings_follow_checked_rows_in_every_language(self):
        self.vm.execute("""
            local L=require('synth_locale')
            search.raw={registered={p=true},monsters=search.eligible}
            search.db.species.X={name='Dragon',rank='X'}
            first.species,first.wantedTarget,first.wantedFinal='X','X',true
            first.xReserveLoss={H1=1,H2=1}
            second.species,second.buildSlot,second.buildTarget='p',2,'p'
            second.buildReserveLoss={H3=1}
            search.buildReport={[2]={status='Preparing',detail='Step'}}
            local labels={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local p={scope={mode='all',base={first,second},byParent={a=first,c=second}},
                    rows={first,second},actionable=true,search=search}
                local model=ui.preview(p)
                local x,build=model.rows[1].sections[1],model.rows[2].sections[1]
                assert(build.kind=='buildReserveLoss' and build.role=='warn' and build.text=='HP提升3 −1',code)
                assert(build.label:find('1') and not labels[build.label] and x.label:find('2'),code)
                labels[build.label]=true
                local review=model.actions[#model.actions]
                assert(review.buildReserveWarning:find(build.label,1,true) and review.xReserveWarning:find(x.label,1,true),code)
                assert(review.buildReserveWarning:find('HP提升3',1,true) and not review.buildReserveWarning:find('HP提升1',1,true),code)
                assert(review.xReserveWarning:find('HP提升1',1,true) and not review.xReserveWarning:find('HP提升3',1,true),code)
                assert(model.description:find(review.reserveWarning,1,true) and review.confirmText:find(review.reserveWarning,1,true),code)
                local summary=review.reviewSummary
                assert(summary.reserveTitle==review.reserveBrief and #summary.reserveDetails==2,code)
                assert(summary.reserveDetails[1]:find(x.label,1,true) and summary.reserveDetails[1]:find(x.text,1,true),code)
                assert(summary.reserveDetails[2]:find(build.label,1,true) and summary.reserveDetails[2]:find(build.text,1,true),code)
                local seen=false
                for _,item in ipairs(review.skillChanges.decreases) do
                    if item.id=='H3' then seen=item.contributions[1].reserveUse==build.label end
                end
                assert(seen,code)
                assert(review.reserveBrief:match('2.*1') and model.routeNotice.brief:find(review.reserveBrief,1,true)==1,code)
                p.rows,p.scope.byParent={second},{c=second}
                local only=ui.preview(p)
                local action=only.actions[#only.actions]
                assert(not action.xReserveWarning and action.buildReserveWarning==action.reserveWarning,code)
                assert(action.reviewSummary.reserveTitle==build.label and #action.reviewSummary.reserveDetails==1,code)
                assert(not action.reserveBrief and only.routeNotice.brief:find(action.reserveWarning,1,true)==1,code)
                assert(action.confirmLabel==review.confirmLabel and not only.description:find(x.label,1,true),code)
                p.rows,p.scope.byParent={first},{a=first}
                local omit=ui.preview(p)
                assert(not omit.actions[#omit.actions].buildReserveWarning and omit.rows[2].sections[1].kind=='build',code)
            end
            first.skills={'H2','H3','Carry'}
            local restored=ui.batchConfirmation(search,{first,second})
            assert(not restored.reserveWarning:find('HP提升3',1,true))
        """)

    def test_build_online_losses_use_exact_batch_totals_even_when_reserves_are_paused(self):
        self.vm.execute("""
            local L=require('synth_locale')
            search.raw={registered={p=true},monsters=search.eligible}
            first.species,first.buildSlot,first.buildTarget='p',1,'p'
            first.buildOnlineLoss={H1=1,H2=1,Old=1}
            search.buildReport={[1]={status='Preparing',detail='Step'}}
            local labels={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local p={scope={mode='all',base={first,second},byParent={a=first,c=second}},
                    rows={first,second},actionable=true,search=search}
                local model=ui.preview(p)
                local review=model.actions[#model.actions]
                local warn=assert(review.onlineWarning,code)
                local last,other=warn:match('^([^\\n]+)\\n(.+)$')
                assert(last and other and not labels[last],code)
                labels[last]=true
                assert(last:find('HP提升1',1,true) and not last:find('智力提升4',1,true),code)
                assert(other:find('智力提升4 −2',1,true) and other:find(L.reviewStock(1,true),1,true),code)
                assert(not warn:find('HP提升2',1,true),code)
                assert(not review.reserveWarning and not review.buildReserveWarning,code)
                assert(review.reviewSummary.onlineWarning==warn and review.confirmText:find(warn,1,true)==1,code)
                assert(model.routeNotice.brief:find(warn,1,true)==1 and model.rows[1].sections[1].kind=='buildOnlineLoss',code)
                local pages=require('preview_pages').batchReview(review)
                assert(pages[1]:find(warn,1,true),code)
                local help=require('reserve_view').buildReserveHelp()
                local guide=require('workshop_guide').model('builds')
                assert(guide.rows[9].sections[2].text:find(help,1,true) and help:find('F9',1,true),code)
                assert(require('reserve_view').editor('H1','Tier',50,50,false,true,true).description:find(help,1,true),code)
            end
            L.set('zh-Hans')
            first.buildReserveLoss={H1=1}
            local action=ui.batchConfirmation(search,{first,second})
            assert(action.buildReserveWarning and not action.buildReserveWarning:find('HP提升1',1,true))
            assert(action.onlineWarning:find('将失去最后一份',1,true))
            assert(not ui.batchConfirmation(search,{second}).onlineWarning)
        """)

    def test_monster_routes_include_intermediate_births_and_goals_but_not_cleanup(self):
        self.vm.execute("""
            local L=require('synth_locale')
            local panel=require('mouse_panel')
            search.raw={registered={p=true},monsters=search.eligible}
            search.db.species.X={name='Dragon',rank='X'}
            first.species,first.wantedTarget,first.wantedFinal='p','X',false
            first.xReserveLoss={H1=1}
            second.species,second.wantedTarget,second.wantedFinal='X','X',true
            local base={first,second}
            for _,key in ipairs({'routeCarry','routeSwap','ordinary'}) do
                local a,b=key..'1',key..'2'
                search.byId[a],search.byId[b]=parent(a,{'New'}),parent(b,{'Ward'})
                base[#base+1]={a=a,b=b,species='p',name='Cleanup',rank=1,skills={'New','Ward'},[key]='X'}
            end
            local p={scope={mode='all',base=base,byParent={a=first,c=second}},
                rows={first,second},actionable=true,search=search}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local model=ui.preview(p)
                assert(model.facets[2].id=='monsterRoute' and
                    model.facets[2].label==L.t('怪物路线','Monster routes'),code)
                local state=panel.bind(nil,model,function() error('filter changed selection') end)
                panel.facet(state,'monsterRoute')
                local shown=panel.page(state)
                assert(#shown==2 and shown[1].material and shown[2].finalGoal,code)
                assert(shown[1].targetName=='Dragon' and shown[1].sections[1].kind=='xReserveLoss',code)
                panel.facet(state,'material')
                local ingredients=panel.page(state)
                assert(#ingredients==1 and ingredients[1]==shown[1],code)
                assert(#model.rows==5 and #p.rows==2,code)
                local review=model.actions[#model.actions]
                assert(review.reviewRows==p.rows and review.xReserveWarning:find('HP提升1',1,true),code)
                assert(review.xReserveWarning:find(shown[1].sections[1].label,1,true),code)
            end
        """)

    def test_registered_target_leaves_no_stale_preview_notice_and_shared_s_remains(self):
        self.vm.execute("""
            require('synth_locale').set('en')
            search.raw={registered={X=true},monsters=search.eligible}
            search.db.species.X={name='Chiron',rank='X',catalogId='ケイローン'}
            search.db.species.S={name='Dragonlord',rank='S',catalogId='竜王'}
            first.species,first.wantedTarget,first.wantedFinal='X','X',true
            second.species,second.routeCarry='p','X'
            search.wanted={'X'}
            search.wantedRoute={goals={X={manual=true,blockers={missing=true}}},rows={first}}
            local p={scope={mode='all',base={first,second},byParent={a=first,c=second}},
                rows={first,second},actionable=true,search=search}
            local done=ui.preview(p)
            assert(not done.routeNotice and not done.routeReserveCount)
            assert(not done.description:find('monster goal',1,true))
            assert(not done.rows[1].facets.monsterRoute and not done.rows[2].routeBadge)
            search.wanted[2]='S'
            first.alsoTargets={S=true}
            search.wantedRoute.goals.S={ready=1}
            local mixed=ui.preview(p)
            assert(mixed.rows[1].targetName=='Dragonlord' and mixed.rows[1].material)
            assert(not mixed.rows[1].finalGoal and mixed.rows[1].facets.monsterRoute)
            assert(mixed.description:find('1 selected pairs',1,true))
        """)

    def test_preview_and_review_surface_conditional_training_for_the_relevant_goals(self):
        self.vm.execute("""
            local status=require('rare_route_status')
            local locale=require('synth_locale')
            search.db.species.X={name='Goal X'}; search.db.species.Y={name='Goal Y'}
            search.db.species.Z={name='Goal Z'}
            search.db.species.A={name='Slime'}; search.db.species.B={name='Dragon'}
            search.wanted={'X','Y','Z'}
            search.wantedRoute={goals={X={gateTraining={A=45}},Y={gateTraining={B=68}},
                Z={manual=true,blockers={missing=true}}},rows={}}
            first.species,first.wantedTarget='p','X'
            second.species,second.wantedTarget='p','Y'
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local train=locale.t('需练到 %d 级','Train to level %d')
                local preview=ui.preview({scope={mode='all',base={first},byParent={a=first}},
                    rows={first},actionable=true,search=search}).description
                assert(preview:find('Goal X · '..status.gateLabel(),1,true) and
                    preview:find('Slime · '..train:format(45),1,true) and
                    preview:find('Dragon · '..train:format(68),1,true) and preview:find('Goal Z',1,true),code)
                local review=ui.batchConfirmation(search,{first}).confirmText
                assert(review:find('Slime · '..train:format(45),1,true) and
                    not review:find('Goal Y',1,true) and not review:find('Goal Z',1,true),code)
                assert(ui.batchConfirmation(search,{second}).confirmText:find('Dragon · '..train:format(68),1,true))
                first.alsoTargets={Y=true}
                assert(ui.batchConfirmation(search,{first}).confirmText:find('Goal Y',1,true))
                first.alsoTargets=nil
                assert(status.summary(search,{})=='',code)
            end
        """)

    def test_offspring_grouped_by_species_id_with_fresh_checks_and_localized_names(self):
        self.vm.execute("""
            search.raw={registered={a=true}}
            search.db.species.a={name='A'}
            search.db.species.b={name='A'}
            search.byId.e=parent('e',{'Old'})
            search.byId.f=parent('f',{'New'})
            first.species,second.species='b','a'
            local third={a='e',b='f',species='b',name='unused',skills={'Ward'}}
            local all=ui.batchConfirmation(search,{first,second,third})
            local batch=all.offspring
            assert(batch.total==3 and #batch.kinds==2 and batch.newKinds==1 and batch.unidentified==0)
            assert(batch.kinds[1].name=='A' and batch.kinds[1].id=='b' and batch.kinds[1].count==2 and batch.kinds[1].new)
            assert(batch.kinds[2].name=='A' and batch.kinds[2].id=='a' and batch.kinds[2].count==1 and not batch.kinds[2].new)
            assert(all.confirmText:find('预计子代 3 只，共 2 种',1,true))
            local revised=ui.batchConfirmation(search,{second})
            assert(revised.offspring.total==1 and #revised.offspring.kinds==1 and revised.offspring.newKinds==0)
            assert(not revised.confirmText:find('新开图鉴',1,true))
            search.raw.registered=nil
            assert(not ui.batchConfirmation(search,{first}).offspring.kinds[1].new)
            require('synth_locale').set('en')
            local english=ui.batchConfirmation(search,{second})
            assert(english.confirmText:find('Expected offspring: 1 across 1 species',1,true))
            local pages=require('preview_pages').batchReview(english)
            assert(pages[#pages]:find('Offspring by species',1,true))
        """)

    def test_review_uses_only_checked_rows_and_their_recalculated_inheritance(self):
        self.vm.execute("""
            local previewRows={first,second}
            local recalculated={a='a',b='b',name='子代一',rank=1,skills={'New','Old','H2'},spend=3}
            local rows={recalculated}
            local p={scope={mode='manual',base=previewRows,byParent={a=recalculated}},rows=rows,actionable=true,search=search}
            local model=ui.preview(p)
            local action=model.actions[#model.actions]
            assert(action.id=='all' and action.reviewRows==rows and action.confirmText:find('3 技能点',1,true))
            assert(entries(action.skillChanges.decreases)=='HP提升1 x1、HP提升2 x1、防御力提升4 x1')
            assert(entries(action.skillChanges.increases)=='火焰防护 x1')
            p.rows,p.scope.byParent={},{}
            for _,button in ipairs(ui.preview(p).actions) do assert(button.id~='all') end
        """)

    def test_equal_totals_one_sided_totals_and_distinct_ids_with_same_label(self):
        self.vm.execute("""
            search.byId.a=parent('a',{'H1'})
            search.byId.b=parent('b',{'Ward'})
            first.skills={'Ward','H1'}
            local function changes() return assert(ui.batchConfirmation(search,{first})).skillChanges end
            local c=changes()
            assert(#c.decreases==0 and #c.increases==0)
            first.skills={'New','Ward','H1'}
            c=changes(); assert(#c.decreases==0 and entries(c.increases)=='火焰防护 x1')
            first.skills={'Ward'}
            c=changes(); assert(#c.increases==0 and entries(c.decreases)=='HP提升1 x1')
            search.db.skills.Alias={name='HP提升1'}
            first.skills={'Ward','Alias'}
            c=changes(); assert(c.decreases[1].id=='H1' and c.increases[1].id=='Alias')
        """)

    def test_one_net_loss_reveals_four_gains_and_five_losses_across_every_changed_pair(self):
        self.vm.execute("""
            local rows,monsters={},{}
            local function pair(left,right,child)
                local i=#rows+1
                local a,b=parent('a'..i,left),parent('b'..i,right)
                a.nickname,b.nickname='甲'..i,'乙'..i
                search.byId[a.id],search.byId[b.id]=a,b
                table.insert(monsters,a); table.insert(monsters,b)
                rows[i]={a=a.id,b=b.id,skills=child,name='子'..i}
            end
            for i=1,4 do pair({'H1'},{'Ward'},{'H3','Ward'}) end
            pair({'H3'},{'H3'},{'New'})
            pair({'H3'},{'H3'},{'New','H3'})
            pair({'H3'},{'H3'},{'New'})
            pair({'H3'},{'Ward'},{'H3','Ward'})
            table.insert(monsters,parent('spare',{'H3'}))
            search.raw={monsters=monsters}
            search.index={caps={H3=150}}
            local changes=assert(ui.batchConfirmation(search,rows)).skillChanges
            local item
            for _,entry in ipairs(changes.decreases) do if entry.id=='H3' then item=entry end end
            assert(item and item.count==1 and item.added==4 and item.removed==5)
            assert(item.stockBefore==8 and item.stockAfter==7 and item.cap==150)
            assert(#item.contributions==7)
            for i,delta in ipairs({1,1,1,1,-2,-1,-2}) do
                local c=item.contributions[i]
                assert(c.pairIndex==i and c.pairId=='a'..i and c.parentA=='a'..i and c.parentB=='b'..i)
                assert(c.parents=='甲'..i..' × 乙'..i and c.child=='子'..i)
                assert(c.delta==delta and c.after-c.before==delta and c.reason~='')
            end
            local collapsed=item.contributions[6]
            assert(collapsed.before==2 and collapsed.after==1 and collapsed.reason:find('合并继承',1,true))
            assert(collapsed.inherited=='火焰防护、HP提升3')
            table.remove(rows,6)
            changes=assert(ui.batchConfirmation(search,rows)).skillChanges
            for _,list in pairs(changes) do for _,entry in ipairs(list) do assert(entry.id~='H3') end end
            assert(item.removed==5 and #item.contributions==7)
        """)

    def test_reasons_distinguish_observed_materials_alternative_routes_and_innate_trees(self):
        self.vm.execute("""
            search.db.skills.I3={name='智力提升3'}
            search.db.skills.I4={name='智力提升4'}
            search.db.species.child={name='子代',innate='New'}
            search.db.maxPoints={I3=100,I4=200}
            search.index={caps=search.db.maxPoints,terminal={I4=true},
                recipes={nextSkills={I3={'I4'}},special={}}}
            search.byId.a=parent('a',{'I3'})
            search.byId.a.skills[1].points=70
            search.byId.b=parent('b',{'Ward'})
            local row={a='a',b='b',species='child',skills={'I4','New','Ward'},upgrades={'I4'},goalSkill='I4',
                allocation={a={skills={{id='I3',add=30}}}}}
            local function details()
                local changes=assert(ui.batchConfirmation(search,{row})).skillChanges
                local items={}
                for _,list in pairs(changes) do for _,item in ipairs(list) do items[item.id]=item end end
                return items
            end
            local items=details()
            local drop=items.I3.contributions[1]
            assert(items.I3.cap==100 and items.I4.cap==200)
            assert(drop.reason:find('进化材料',1,true) and drop.reason:find('智力提升4',1,true))
            assert(drop.inherited:find('智力提升4（毕业、进化）',1,true) and not drop.inherited:find('目标',1,true),drop.inherited)
            assert(items.I4.contributions[1].reason:find('由智力提升3进化',1,true))
            assert(items.New.contributions[1].reason:find('固有技能',1,true))
            search.db.maxPoints.Ward=1; search.index.recipes.nextSkills.Ward={'I4'}
            items=details()
            assert(not items.I3.contributions[1].reason:find('材料',1,true))
            assert(items.I3.contributions[1].reason:find('三个继承位',1,true))
            assert(not items.I4.contributions[1].reason:find('由智力提升3',1,true))
        """)

    def test_incomplete_input_or_duplicate_parents_cannot_request_batch_confirmation(self):
        self.vm.execute("""
            assert(not ui.batchConfirmation(search,{first,first}))
            assert(not ui.batchConfirmation(search,{}))
            first.skills=nil
            assert(not ui.batchConfirmation(search,{first}))
            local p={scope={mode='all',base={first},byParent={a=first}},rows={first},actionable=true,search=search}
            local model=ui.preview(p)
            assert(model.screen=='status' and model.description:find('请重新搜索',1,true))
            for _,button in ipairs(model.actions) do assert(button.id~='all') end
            first.skills={'H1'}
            search.byId.b=nil
            assert(not ui.batchConfirmation(search,{first}))
        """)
