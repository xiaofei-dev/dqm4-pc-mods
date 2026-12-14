"""Parent spending must be matched by ID, even when names are identical."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class OffspringDetails(TestCase):
    def test_parent_and_source_metadata_does_not_depend_on_translated_text(self):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            local locale=require('synth_locale')
            local ui=require('workshop_ui')
            local a={id='02',kind='one',level=30,plus=15,unspent=95,skills={{id='a',points=5}}}
            local b={id='01',kind='two',level=30,plus=17,unspent=70,skills={{id='b',points=30}}}
            local pair={a=a.id,b=b.id,species='three',name='Child',rank=7,
                skills={'c'},upgrades={'c'},combinations={'c'},spend=165,skillPoints={0},
                allocation={[b.id]={skills={{id='b',add=70}}},[a.id]={skills={{id='a',add=95}}}}}
            local search={raw={monsters={a,b},registered={}},byId={[a.id]=a,[b.id]=b},eligible={a,b},
                db={species={one={name='Twin'},two={name='Twin'},three={name='Child'}},
                    skills={a={name='Power'},b={name='Ward'},c={name='Combined'}}},
                index={terminal={c=true},caps={a=100,b=100},recipes={nextSkills={},special={['a\0b']={'c'}}}}}
            local function sections()
                local scope={base={pair},byParent={[a.id]=pair},mode='all'}
                local preview=ui.preview({scope=scope,rows={pair},search=search,actionable=true})
                local result={}
                for _,s in ipairs(preview.rows[1].sections) do
                    if s.talents then result[s.kind]=s.talents end
                end
                return result
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local s=sections()
                assert(s.spent[1].name=='Power' and s.spent[1].parentIndex==1 and s.spent[1].amount==95)
                assert(s.spent[2].name=='Ward' and s.spent[2].parentIndex==2 and s.spent[2].amount==70)
                assert(s.omitted[1].parentIndex==1 and s.omitted[2].parentIndex==2)
                assert(s.inherited[1].points==0 and table.concat(s.inherited[1].sources,',')=='Power,Ward')
            end
            -- Ambiguous recipes must not produce a guessed source.
            search.index.recipes.nextSkills.a={'c'}
            assert(#sections().inherited[1].sources==0)
        """)
