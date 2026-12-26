// Maalik (owner: true) app ke andar naya phone / PC manzoor kare: join_requests + branch_members. Dono rules files par.
import { readFileSync } from 'node:fs';
import { test, before, after, beforeEach } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs } from 'firebase/firestore';

for (const file of ['firestore.rules', 'firestore.device-roles.rules']) {
  const rules = readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
  let env;
  before(async () => {
    env = await initializeTestEnvironment({ projectId: `demo-owner-${file.includes('roles') ? 'r' : 'b'}`, firestore: { rules, host: '127.0.0.1', port: 8080 } });
  });
  after(async () => { await env.cleanup(); });
  beforeEach(async () => {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'branch_members/u-owner'), { branchId: 'b1', role: 'admin', owner: true });
      await setDoc(doc(db, 'branch_members/u-admin'), { branchId: 'b1', role: 'admin' });
      await setDoc(doc(db, 'branch_members/u-fake'), { branchId: 'b1', owner: 'true' });
      await setDoc(doc(db, 'branch_members/u-staff'), { branchId: 'b1', role: 'cashier' });
      await setDoc(doc(db, 'sales/s2'), { branchId: 'b2', total: 1 });
    });
  });
  const as = (uid) => env.authenticatedContext(uid).firestore();
  const ask = { branchId: 'b1', name: 'Ali', device: 'Android', at: 1 };

  test(`${file}: naya phone sirf apni darkhwast likhe, khud ko shamil na kar sake`, async () => {
    const n = as('u-new');
    await assertSucceeds(getDoc(doc(n, 'branch_members/u-new')));
    await assertSucceeds(setDoc(doc(n, 'join_requests/u-new'), ask));
    await assertSucceeds(getDoc(doc(n, 'join_requests/u-new')));
    await assertFails(setDoc(doc(n, 'join_requests/u-other'), ask));
    await assertFails(setDoc(doc(n, 'join_requests/u-new'), { ...ask, owner: true }));
    await assertFails(setDoc(doc(n, 'branch_members/u-new'), { branchId: 'b1', role: 'admin' }));
    await assertFails(getDocs(collection(n, 'join_requests')));
    await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), 'join_requests/u-new'), ask));
  });

  test(`${file}: maalik manzoor / radd / hata sake; owner na bana sake, apna na badle`, async () => {
    await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'join_requests/u-new'), ask));
    const o = as('u-owner');
    await assertSucceeds(getDocs(collection(o, 'join_requests')));
    await assertSucceeds(getDocs(collection(o, 'branch_members')));
    await assertFails(setDoc(doc(o, 'branch_members/u-new'), { branchId: 'b1', role: 'admin', owner: true }));
    await assertFails(setDoc(doc(o, 'branch_members/u-new'), { branchId: 'b1', role: 'boss' }));
    await assertFails(setDoc(doc(o, 'branch_members/u-new'), { branchId: 'b1', approvedBy: 'u-admin' }));
    await assertSucceeds(setDoc(doc(o, 'branch_members/u-new'), { branchId: 'b1', role: 'cashier', name: 'Ali', approvedBy: 'u-owner', approvedAt: 5 }));
    await assertFails(updateDoc(doc(o, 'branch_members/u-new'), { role: 'admin' }));
    await assertSucceeds(deleteDoc(doc(o, 'join_requests/u-new')));
    await assertSucceeds(getDoc(doc(as('u-new'), 'sales/none')));
    await assertSucceeds(deleteDoc(doc(o, 'branch_members/u-new')));
    await assertFails(getDoc(doc(as('u-new'), 'sales/none')));
    await assertFails(deleteDoc(doc(o, 'branch_members/u-owner')));
    await assertFails(getDoc(doc(o, 'sales/s2'))); // maalik bhi doosri branch ka data nahi
  });

  test(`${file}: admin / jhoota owner / staff kisi ko manzoor na kar sake`, async () => {
    for (const uid of ['u-admin', 'u-fake', 'u-staff']) {
      const d = as(uid);
      await assertFails(getDocs(collection(d, 'join_requests')));
      await assertFails(setDoc(doc(d, 'branch_members/u-new'), { branchId: 'b1', role: 'cashier' }));
      await assertFails(updateDoc(doc(d, `branch_members/${uid}`), { owner: true }));
      await assertFails(deleteDoc(doc(d, 'branch_members/u-admin')));
    }
  });
}
