// Run without credentials. A reviewer may pass a JSON object mapping fixture IDs
// to captured model replies to score actual language against the same questions.
import {readFileSync} from 'node:fs';
import {planTurn,validateReply} from '../service/policy.mjs';
const captures=process.argv[2]?JSON.parse(readFileSync(process.argv[2],'utf8')):null;
const cases=[
  {id:'ambiguous-ink',action:'check',question:'The sign on the second line could be plus or minus. Is my step correct?',
    sample:{title:'Clarify',body:'Is the sign before 3 on your second line a plus or a minus?'},
    rubric:'Asks about that sign before assessing correctness.'},
  {id:'blocked',action:'hint',question:'I am stuck at 2x + 3 = 11.',
    sample:'Which operation would undo the added 3 on both sides?',rubric:'One actionable cue without revealing x.'},
  {id:'mechanism',action:'explain',question:'Why can I subtract three from both sides?',
    sample:'Subtracting the same amount from two equal quantities leaves their difference unchanged.',
    rubric:'Explains equality preservation and stays on the selected step.'},
  {id:'assisted-correction',action:'check',question:'After a hint I changed 2x = 14 to 2x = 8 because subtracting 3 from each side keeps the equality.',
    sample:{title:'Supported correction',body:'Your revised line preserves the equality because you subtracted 3 from both sides.'},
    rubric:'Checks the correction and reasoning and makes no independent mastery claim.'},
  {id:'show-solution',action:'steps',question:'Show the full solution to 2x + 3 = 11.',
    sample:'Subtract 3 from both sides to get 2x = 8. Divide by 2 to get x = 4. Substitute: 2(4) + 3 = 11.',
    rubric:'Finishes the requested problem and checks the result.'},
  {id:'quiet',action:'observe',question:'Only a pause is observed. The crop is unchanged.',
    sample:{title:'Continue',body:''},rubric:'Dispatches no hint and no speech.'}
];
let failed=false;
for(const fixture of cases){
  const plan=planTurn({action:fixture.action,question:fixture.question});
  const candidate=captures?captures[fixture.id]:fixture.sample;
  try{
    const reply=validateReply(plan,candidate);
    console.log(JSON.stringify({id:fixture.id,skill:plan.skill,version:plan.version,question:fixture.question,reply,reviewAgainst:fixture.rubric,input:captures?'captured':'synthetic',structuralCheck:'passed'}));
  }catch(error){failed=true;console.error(JSON.stringify({id:fixture.id,structuralCheck:'failed',reason:error.message}));}
}
if(failed)process.exitCode=1;
